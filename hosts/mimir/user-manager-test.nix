# NixOS VM test for ./user-manager.nix: tom's user manager waits for /data, a failed /data
# still lets tom in, and switching the drop-in in and out never touches the running manager.
#
# The node is mimir's own configuration.nix (features/nixos/etc-overlay/node.nix: every profile
# and feature, real STIG hardening, only disko left out) with the real /data entry from
# ./filesystems.nix (qemu-vm drops the host's fileSystems), a blank disk for it, tom lingering as
# on mimir, and a test key for tom.
#
#   1. Boot with /data FAILED: the blank disk has no LABEL=data, as when a dead member keeps
#      RAID5 from assembling. The device job times out, data.mount fails, nfs-server refuses,
#      and the host is reachable: tom logs in over SSH (first attempt timed and reported), and
#      user@1000 started only once data.mount's job had ended.
#   2. Make the disk LABEL=data and install two units the way the trader units are installed:
#      one linked through a checkout symlink into /data (trader-serve, -recorder, the timers),
#      one a real file in ~/.config whose log is on /data (trader-paper-*).
#   3. Boot with /data GOOD: user@1000 started after /data was mounted, and both units loaded
#      and are running, with no daemon-reload.
#   4. Switch LIVE out of the drop-in and back in: user@1000 and the unit under it keep their
#      PIDs both ways (X-StopOnRemoval=false, X-RestartIfChanged=false).
#
#   nix build .#checks.x86_64-linux.mimir-user-manager-after-data
{
  pkgs,
  inputs,
}: let
  inherit (inputs.nixpkgs) lib;
  host = import ../../features/nixos/etc-overlay/node.nix {
    inherit inputs;
    hostname = "mimir";
  };
  user = host.settings.username;
  keys = import (pkgs.path + "/nixos/tests/ssh-keys.nix") pkgs;
  py = builtins.toJSON;
in
  pkgs.testers.runNixOSTest {
    name = "mimir-user-manager-after-data";
    inherit (host) node;

    nodes.machine = {
      config,
      extendModules,
      ...
    }: {
      imports = [host.module];
      options.mimirUserManager = {
        without = lib.mkOption {
          type = lib.types.raw;
          description = "This node with ./user-manager.nix turned off.";
        };
        isWithout = lib.mkEnableOption "the extension of the node without the drop-in";
      };
      config = {
        system.switch.enable = true;
        # The real entry, as on mimir: LABEL=data, btrfs, nofail.
        virtualisation.fileSystems."/data" = (import ./filesystems.nix).fileSystems."/data";
        # /dev/vdb, blank on the first boot; it keeps its contents across the reboot.
        virtualisation.emptyDiskImages = [1024];
        # mimir's own value (systemd's default, 90 s); the test instrumentation sets 300 s for
        # slow VMs. The failed boot below waits exactly this long for LABEL=data, as mimir would.
        systemd.settings.Manager.DefaultDeviceTimeoutSec = lib.mkForce "90s";
        users.users.${user} = {
          linger = true;
          openssh.authorizedKeys.keys = [keys.snakeOilEd25519PublicKey];
        };
        mimirUserManager.without = extendModules {
          modules = [
            {
              mimir.userManagerAfterData = lib.mkForce false;
              mimirUserManager.isWithout = true;
            }
          ];
        };
        # The script's string context is dropped; the switch target reaches the store this way.
        system.extraDependencies = lib.optional (!config.mimirUserManager.isWithout) config.mimirUserManager.without.config.system.build.toplevel;
      };
    };

    testScript = {nodes, ...}: let
      base = nodes.machine;
      without = base.mimirUserManager.without.config;
      inherit (base.users.users.${user}) home;
    in ''
      import time

      USER = ${py user}
      HOME = ${py home}
      UID = "1000"
      KEY = "/root/operator-key"
      WITHOUT = "${without.system.build.toplevel}"
      SSH = (
          f"ssh -n -i {KEY} -o BatchMode=yes -o StrictHostKeyChecking=no "
          f"-o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes {USER}@localhost"
      )
      DROPIN = f"/etc/systemd/system/user@{UID}.service.d/overrides.conf"
      MGR = f"user@{UID}.service"


      def show(unit, prop, user=False):
          scope = f"--user -M {USER}@ " if user else ""
          return machine.succeed(f"systemctl {scope}show -P {prop} {unit}").strip()


      def mono(unit, prop):
          return int(show(unit, prop))


      def journal_mono(pattern):
          # Monotonic µs of the first journal line of this boot matching pattern.
          out = machine.succeed(
              f"journalctl -b -o short-monotonic --no-pager --grep '{pattern}' | grep -v '^--' | head -1"
          )
          assert out.strip(), f"no journal line matches {pattern!r}"
          return int(float(out.split("]")[0].strip("[ ")) * 1_000_000)


      def ordered_after_data():
          after = show(MGR, "After").split()
          assert "data.mount" in after, after
          for dep in ("Requires", "Wants", "BindsTo", "Requisite"):
              assert "data.mount" not in show(MGR, dep).split(), f"{MGR} {dep}= data.mount"


      machine.start()

      with subtest("boot with /data failed: host reachable, tom logs in"):
          machine.wait_for_unit("sshd.service")
          print(machine.succeed("systemctl show -p DefaultDeviceTimeoutUSec -p DefaultTimeoutStartUSec"))
          machine.succeed(f"install -m 600 ${keys.snakeOilEd25519PrivateKey} {KEY}")
          pending = machine.succeed("systemctl list-jobs --no-legend --plain | grep -E 'data.mount|user@' || true")
          print(f"jobs at first login attempt:\n{pending}")
          t0 = time.monotonic()
          rc, out = machine.execute(f"{SSH} id -un 2>&1")
          print(f"first SSH login as {USER}: rc={rc} after {time.monotonic() - t0:.1f}s: {out.strip()}")
          # A login during the wait is held until data.mount's job ends (logind's session waits
          # for user@1000), and then goes through.
          assert rc == 0 and out.strip().endswith(USER), f"tom could not log in while /data failed:\n{out}"
          machine.succeed(f"{SSH} id -un | grep -x {USER}")
          machine.wait_for_unit(MGR)
          machine.fail("findmnt /data")
          assert show("data.mount", "ActiveState") != "active"
          # nofail kept: the system came up without /data. NFS refused to serve the empty dir.
          machine.wait_for_unit("multi-user.target")
          machine.fail("systemctl is-active nfs-server.service")
          ordered_after_data()
          # user@1000 waited for data.mount's job to end, and started once it had.
          failed_at = journal_mono("Dependency failed for /data")
          started_at = mono(MGR, "InactiveExitTimestampMonotonic")
          print(f"data.mount failed at {failed_at / 1e6:.1f}s, {MGR} started at {started_at / 1e6:.1f}s")
          assert started_at >= failed_at, "user manager started before data.mount's job ended"
          print(machine.succeed("systemctl --failed --no-legend --plain"))

      with subtest("make /data, install units the way the trader units are installed"):
          machine.succeed("mkfs.btrfs -f -L data /dev/vdb")
          machine.succeed("udevadm settle")
          machine.succeed("systemctl start data.mount")
          machine.succeed("findmnt /data")
          machine.succeed(
              f"mkdir -p /data/checkout/deploy && chown -R {USER}: /data/checkout",
              f"runuser -u {USER} -- ln -sfn /data/checkout {HOME}/checkout",
              # ~/.config is root's in the VM (created before the home); the units are tom's.
              f"mkdir -p {HOME}/.config/systemd/user/default.target.wants",
              f"chown -R {USER}: {HOME}/.config/systemd",
          )
          # Linked: the unit file itself is on /data, reached through the checkout symlink.
          machine.succeed(
              "printf '%s\\n' '[Unit]' 'Description=linked into /data' '[Service]' "
              "'ExecStart=/run/current-system/sw/bin/sleep infinity' "
              "'[Install]' 'WantedBy=default.target' > /data/checkout/deploy/probe-linked.service",
              f"chown {USER}: /data/checkout/deploy/probe-linked.service",
              f"runuser -u {USER} -- ln -sfn {HOME}/checkout/deploy/probe-linked.service {HOME}/.config/systemd/user/probe-linked.service",
              f"runuser -u {USER} -- ln -sfn /data/checkout/deploy/probe-linked.service {HOME}/.config/systemd/user/default.target.wants/probe-linked.service",
          )
          # Real file: loads without /data, but its log is on /data (209/STDOUT without it).
          machine.succeed(
              "printf '%s\\n' '[Unit]' 'Description=real file, log on /data' '[Service]' "
              f"'WorkingDirectory={HOME}/checkout' "
              "'ExecStart=/run/current-system/sw/bin/sleep infinity' "
              f"'StandardOutput=append:{HOME}/checkout/probe-file.log' "
              f"'[Install]' 'WantedBy=default.target' > {HOME}/.config/systemd/user/probe-file.service",
              f"chown {USER}: {HOME}/.config/systemd/user/probe-file.service",
              f"runuser -u {USER} -- ln -sfn {HOME}/.config/systemd/user/probe-file.service {HOME}/.config/systemd/user/default.target.wants/probe-file.service",
          )
          machine.shutdown()

      with subtest("boot with /data good: units load and run with no daemon-reload"):
          machine.start()
          machine.wait_for_unit(MGR)
          machine.succeed("findmnt /data")
          ordered_after_data()
          mounted_at = mono("data.mount", "ActiveEnterTimestampMonotonic")
          started_at = mono(MGR, "InactiveExitTimestampMonotonic")
          print(f"data.mount mounted at {mounted_at / 1e6:.1f}s, {MGR} started at {started_at / 1e6:.1f}s")
          assert started_at >= mounted_at, "user manager started before /data was mounted"
          for unit in ("probe-linked.service", "probe-file.service"):
              assert show(unit, "LoadState", user=True) == "loaded", unit
              machine.wait_until_succeeds(f"systemctl --user -M {USER}@ is-active {unit}", timeout=60)
              assert show(unit, "NRestarts", user=True) == "0", f"{unit} needed a restart"

      with subtest("switch live out of the drop-in and back: the manager is left alone"):
          base_system = machine.succeed("readlink -f /run/current-system").strip()

          def pids():
              return (show(MGR, "MainPID"), show("probe-linked.service", "MainPID", user=True))

          before = pids()
          print(f"before: {MGR} {before[0]}, probe-linked {before[1]}")
          for target, label, present in ((WITHOUT, "out", False), (base_system, "in", True)):
              rc, out = machine.execute(f"{target}/bin/switch-to-configuration test 2>&1")
              print(f"switch {label}: rc={rc}\n{out[-3000:]}")
              machine.succeed(f"test {'-e' if present else '! -e'} {DROPIN}")
              assert ("data.mount" in show(MGR, "After").split()) == present, label
              assert show(MGR, "ActiveState") == "active", f"{MGR} not active after switch {label}"
              assert pids() == before, f"switch {label} touched the manager: {before} -> {pids()}"
    '';
  }
