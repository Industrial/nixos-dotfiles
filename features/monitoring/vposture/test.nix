# vposture (GH-347, GH-351) under the STIG base-safe profile (mimir's), switched in and out
# of a running system: the lessons of vhealth (#230: probe as the service's own user, with
# the real hardening) and vdaemon-proxy (#192: a live switch, not only a fresh boot).
#
#   nix build .#checks.x86_64-linux.vposture-vm
#
# Covered:
#   1. the system boots without vposture; a live switch into the `vposture` specialisation
#      starts it, and restarts no other unit (sshd and the node exporter keep their
#      invocation);
#   2. as its own user, under base-safe, it reads the sockets, the kernel command line, the
#      TPM state and ssh-audit's view of the local sshd: those sources are up; Secure Boot
#      is down (no EFI in the VM) and the file is still written; the declared half is there;
#   3. `vposture observed --json` runs as a normal user and as the vposture user;
#   4. a socket a normal user opens on every interface, on a port the allowlist does not
#      name, raises vposture_unlisted_sockets and appears in vposture_unlisted; closed, it
#      goes; a loopback socket never counts;
#   5. a live switch back out stops it, removes its files, and restarts nothing else.
{pkgs}: let
  inherit (pkgs) lib;
in
  pkgs.testers.runNixOSTest {
    name = "vposture-vm";

    node.specialArgs.settings = {
      username = "alice";
      hostname = "machine";
    };

    nodes.machine = {...}: {
      # Every fleet host already runs the textfile collector (vexporter, vhealth): the
      # switch must restart nothing that is already there.
      imports = [../../security/stig/profiles/base-safe.nix ../textfile-collector.nix];
      services.timesyncd.enable = lib.mkForce true;
      services.openssh.enable = true;
      services.prometheus.exporters.node.enable = true;
      users.users.alice = {
        isNormalUser = true;
        uid = 1000;
      };
      environment.systemPackages = [pkgs.jq pkgs.python3];
      virtualisation.memorySize = 1536;
      specialisation.vposture.configuration = {
        imports = [./default.nix];
        features.monitoring.vposture = {
          interval = "3s";
          exposure = [
            {
              proto = "tcp";
              port = 22;
              owner = "sshd";
              reason = "test";
            }
            {
              proto = "tcp";
              port = 9100;
              owner = "node exporter";
              reason = "test";
            }
            {
              proto = "udp";
              ports = [546 546];
              bind = "link-local";
              owner = "dhcpcd";
              reason = "test";
            }
          ];
        };
      };
    };

    testScript = {nodes, ...}: let
      base = nodes.machine.system.build.toplevel;
    in ''
      prom = "/var/lib/prometheus-node-exporter-text/vposture.prom"

      def value(name):
          return float(machine.succeed(f"grep '^{name} ' {prom}").split()[1])

      def up(source):
          return machine.succeed(f"grep -F 'vposture_source_up{{source=\"{source}\"}}' {prom}").split()[1]

      def invocations():
          return machine.succeed("systemctl show -p InvocationID --value sshd.service prometheus-node-exporter.service").split()

      machine.wait_for_unit("multi-user.target")
      machine.wait_for_unit("sshd.service")
      machine.wait_for_unit("prometheus-node-exporter.service")

      with subtest("without the feature there is no vposture"):
          machine.fail("systemctl is-active vposture.service")
          machine.fail(f"test -e {prom}")

      before = invocations()

      with subtest("a live switch in starts vposture and restarts nothing else"):
          machine.succeed("${base}/specialisation/vposture/bin/switch-to-configuration test")
          machine.wait_for_unit("vposture.service")
          machine.wait_until_succeeds(f"grep -qF 'vposture_source_up{{source=\"ssh_audit\"}} 1' {prom}", timeout=90)
          t.assertEqual(invocations(), before)

      with subtest("as its own user, under base-safe, it reads the host"):
          t.assertEqual(machine.succeed("systemctl show -p User --value vposture").strip(), "vposture")
          for source in ["facts", "sockets", "tpm", "cmdline", "ssh_audit"]:
              t.assertEqual(up(source), "1", source)
          # No EFI in a test VM: that source is down and says so; the file is written anyway.
          t.assertEqual(up("secureboot"), "0")
          machine.succeed(f"grep -qF 'vposture_check{{half=\"observed\",check=\"kernel.cmdline_missing\"}} 1' {prom}")
          machine.succeed(f"grep -qF 'vposture_check{{half=\"observed\",check=\"ssh_audit.kex_pq_only\"}}' {prom}")
          machine.succeed(f"grep -qF 'vposture_check{{half=\"declared\",check=\"ssh.no_root_login\"}}' {prom}")
          machine.succeed(f"grep -qF 'vposture_listening{{proto=\"tcp\",addr=\"0.0.0.0\",port=\"22\",bind=\"wildcard\",user=\"root\"}} 1' {prom}")
          # Whatever else the VM listens on is reported; the count is the baseline below.
          print(machine.succeed(f"grep -F 'vposture_unlisted{{' {prom} || true"))
          quiet = value("vposture_unlisted_sockets")
          # A normal user reads both files (node_exporter's own user does too).
          machine.succeed(f"su - alice -c 'cat {prom}' > /dev/null")
          machine.succeed("su - alice -c 'jq -e \".[1].half == \\\"observed\\\"\" /var/lib/prometheus-node-exporter-text/vposture.json'")

      facts = machine.succeed("systemctl cat vposture.service | grep -o '/nix/store/[^ ]*-vposture-facts-[^ ]*\\.json' | head -n1").strip()

      with subtest("vposture observed --json, as a normal user and as the vposture user"):
          for who in ["su - alice -c", "runuser -u vposture -- sh -c"]:
              out = machine.succeed(f"{who} 'vposture observed --facts {facts} --json'")
              t.assertIn('"half": "observed"', out)
              t.assertIn('"id": "exposure.unlisted"', out)

      with subtest("a socket on a port no entry names raises the gauge, and goes when it closes"):
          machine.succeed("su - alice -c 'nohup python3 -m http.server --bind 0.0.0.0 8765 > /dev/null 2>&1 &'")
          machine.succeed("su - alice -c 'nohup python3 -m http.server --bind 127.0.0.1 8766 > /dev/null 2>&1 &'")
          machine.wait_until_succeeds(f"test $(grep '^vposture_unlisted_sockets ' {prom} | cut -d' ' -f2) = {int(quiet) + 1}", timeout=60)
          machine.succeed(f"grep -qF 'vposture_unlisted{{proto=\"tcp\",addr=\"0.0.0.0\",port=\"8765\",bind=\"wildcard\",user=\"alice\"}} 1' {prom}")
          # The loopback one is listed, never judged.
          machine.wait_until_succeeds(f"grep -qF 'port=\"8766\",bind=\"loopback\"' {prom}", timeout=60)
          machine.fail(f"grep -F 'vposture_unlisted{{' {prom} | grep -qF 'port=\"8766\"'")
          machine.succeed("pkill -f 'http.server --bind 0.0.0.0 8765'")
          machine.wait_until_succeeds(f"test $(grep '^vposture_unlisted_sockets ' {prom} | cut -d' ' -f2) = {int(quiet)}", timeout=60)
          machine.succeed("systemctl is-active vposture.service")
          machine.fail("ls -a /var/lib/prometheus-node-exporter-text | grep -q '\\.vposture\\.prom\\.tmp'")

      with subtest("a live switch out stops it, removes its files, and restarts nothing else"):
          machine.succeed("${base}/bin/switch-to-configuration test")
          machine.fail("systemctl is-active vposture.service")
          machine.fail(f"test -e {prom}")
          machine.fail("test -e /var/lib/prometheus-node-exporter-text/vposture.json")
          t.assertEqual(invocations(), before)
          machine.succeed("systemctl is-active sshd.service prometheus-node-exporter.service")
    '';
  }
