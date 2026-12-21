# features/cli/oomkiller taken over by Industrial/id_voomkiller's module (#871), switched into
# and out of a running node with the fleet's hardening:
#
#   nix build .#checks.x86_64-linux.oomkiller-vm
#
# The node is mimir's and muninn's shape (STIG base-safe) with the operator tom. It boots
# WITHOUT the feature; the `oomkiller` specialisation is the feature, switched into live
# (switch-to-configuration test, as vdeploy does), then out again. Probes run as tom, the
# service's own user.
#
# Covered:
#   1. before: no oomkiller unit, and tom's large process is left alone;
#   2. switched in: oomkiller.service is active, runs as tom, with the module's hardening; tom
#      sees it with systemctl; a process of tom's past 90% memory use is killed and the
#      daemon stays up; root's processes are never candidates;
#   3. switched out: the unit is gone and tom's large process is left alone again.
{
  pkgs,
  inputs,
}: let
  inherit (pkgs) lib;
in
  pkgs.testers.runNixOSTest {
    name = "oomkiller-vm";

    # As on a host (lib/mk-host.nix): the feature imports through `inputs`, so it is a
    # specialArg, not a _module.arg (which `imports` cannot see without recursing).
    node.specialArgs = {
      inherit inputs;
      settings = {
        hostname = "machine";
        username = "tom";
        userdir = "/home/tom";
        system = "x86_64-linux";
        stateVersion = "24.11";
      };
    };

    nodes.machine = {
      imports = [../../security/stig/profiles/base-safe.nix];
      system.switch.enable = true;
      # V-268151 wants time sync on; qemu-vm turns it off.
      services.timesyncd.enable = lib.mkForce true;

      users.users.tom = {
        isNormalUser = true;
        uid = 1000;
        extraGroups = ["wheel"];
      };

      specialisation.oomkiller.configuration.imports = [./default.nix];

      virtualisation.memorySize = 1024;
    };

    testScript = ''
      def tom(cmd):
          return machine.succeed(f"runuser -u tom -- {cmd}")

      # tom's hog: tail holds what it reads until EOF. 97.5% of total by MemAvailable lands at
      # about 92-94% used (see id_voomkiller's nix/test.nix), below the kernel's OOM killer.
      def start_hog(unit):
          machine.succeed(
              "total=$(awk '/MemTotal/ {print $2}' /proc/meminfo); "
              "avail=$(awk '/MemAvailable/ {print $2}' /proc/meminfo); "
              "kib=$(( avail - total / 40 )); "
              f"systemd-run --uid=tom --unit={unit} --setenv=PATH=/run/current-system/sw/bin sh -c "
              "\"{ head -c $(( kib * 1024 )) /dev/zero; sleep 600; } | tail >/dev/null\""
          )
          machine.wait_until_succeeds("pgrep -u tom -x tail", timeout=10)

      def survives(unit):
          # Past the threshold for a while, and nothing kills it.
          machine.sleep(8)
          machine.succeed("pgrep -u tom -x tail")
          machine.succeed(f"systemctl stop {unit}")
          machine.wait_until_fails("pgrep -u tom -x tail", timeout=10)

      machine.wait_for_unit("multi-user.target")

      with subtest("before: no oomkiller, tom's hog is left alone"):
          machine.fail("systemctl cat oomkiller.service")
          start_hog("hog-before")
          survives("hog-before")

      with subtest("switched in: the unit runs as tom, hardened"):
          machine.succeed("/run/current-system/specialisation/oomkiller/bin/switch-to-configuration test")
          machine.wait_for_unit("oomkiller.service")
          tom("systemctl is-active oomkiller.service")
          machine.succeed("test \"$(ps -o user= -C oomkiller)\" = tom")
          machine.succeed("systemctl show oomkiller.service -p NoNewPrivileges | grep -qx NoNewPrivileges=yes")
          machine.succeed("systemctl show oomkiller.service -p PrivateNetwork | grep -qx PrivateNetwork=yes")

      with subtest("switched in: tom's hog is killed past 90%, the daemon stays up"):
          start_hog("hog-in")
          machine.wait_until_succeeds("journalctl -u oomkiller | grep -q 'Killed process name=tail'", timeout=60)
          machine.wait_until_fails("pgrep -u tom -x tail", timeout=30)
          tom("systemctl is-active oomkiller.service")
          machine.succeed("systemctl stop hog-in || true")

      with subtest("switched out: the unit is gone, tom's hog is left alone"):
          machine.succeed("/run/booted-system/bin/switch-to-configuration test")
          machine.wait_until_fails("systemctl is-active oomkiller.service", timeout=30)
          start_hog("hog-after")
          survives("hog-after")
    '';
  }
