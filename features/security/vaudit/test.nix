# vaudit (#403) under the STIG base-safe profile (auditd and its rules, the 0600/0700 audit
# log), switched in and out of a running system, with the fleet's real alert path: the
# Prometheus rules of features/monitoring/prometheus, the Alertmanager and ntfy of
# features/monitoring/alerting. The VM plays the alerting host (mimir), with mimir's
# tailnet address on its loopback, so both modules run as they do on the fleet.
#
#   nix build .#checks.x86_64-linux.vaudit-vm
#
# Covered:
#   1. the system boots without vaudit; a live switch into the feature starts it, and
#      restarts no other unit;
#   2. least privilege: a dynamic user `vaudit` with CAP_DAC_READ_SEARCH and nothing else,
#      whose mount namespace holds the audit log and the journal but not /etc/shadow,
#      /var/lib or /boot; as that user the log is refused without the capability and read
#      with it; the STIG's modes on the log are untouched;
#   3. audit events a logged-in user generates (delete, perm_mod, access, execpriv) are
#      counted per rule key and per control in vaudit.json, the metrics and the day's
#      report, with the user's name;
#   4. a kernel "backlog limit exceeded" message raises the counter, and
#      VauditRecordsLost reaches ntfy's `fleet-alerts` topic;
#   5. a restart counts nothing twice;
#   6. a live switch back out stops vaudit, removes its files, and restarts nothing else.
{pkgs}: let
  inherit (pkgs) lib;
  features = import ../../../lib/features.nix {inherit lib;};
  fleet = import ../../../common/fleet.nix;
  ip = fleet.hosts.mimir.tailscaleIp;
in
  pkgs.testers.runNixOSTest {
    name = "vaudit-vm";

    node.specialArgs.settings = {
      username = "alice";
      hostname = "mimir";
    };

    nodes.machine = {...}: {
      imports = [
        ../stig/profiles/base-safe.nix
        # Wrapped, as on a host: the same module (by key) that vaudit pulls in below.
        (features.feature ../../monitoring/textfile-collector.nix)
        ../../monitoring/prometheus
        ../../monitoring/alerting
      ];
      features.monitoring.textfile-collector.enable = true;
      # No host key to decrypt ntfy's credentials with (#759): ntfy keeps open access here,
      # so the test reads the topic without an account. The fleet's access control is
      # features/monitoring/alerting's own suite.
      features.monitoring.alerting.ntfyAuth.enable = false;
      networking.hostName = "mimir";
      services.timesyncd.enable = lib.mkForce true;
      services.prometheus.exporters.node = {
        enable = true;
        port = 9002;
      };
      # A rule result within seconds rather than the default minute.
      services.prometheus.globalConfig.evaluation_interval = "5s";
      users.users.alice = {
        isNormalUser = true;
        uid = 1000;
      };
      environment.systemPackages = [pkgs.curl pkgs.jq pkgs.audit];
      virtualisation = {
        cores = 2;
        memorySize = 2048;
      };

      specialisation.vaudit.configuration = {
        imports = [(features.feature ./default.nix)];
        features.security.vaudit = {
          enable = true;
          interval = "5s";
        };
      };
    };

    testScript = {nodes, ...}: let
      base = nodes.machine.system.build.toplevel;
    in ''
      import json

      dir = "/var/lib/prometheus-node-exporter-text"
      prom = f"{dir}/vaudit.prom"

      def metric(name):
          for line in machine.succeed(f"cat {prom}").splitlines():
              if line.startswith(name + " "):
                  return float(line.split()[1])
          raise Exception(f"{name} not in {prom}")

      def summary():
          return json.loads(machine.succeed(f"cat {dir}/vaudit.json"))

      def key(name):
          return [k for k in summary()["today"]["keys"] if k["key"] == name][0]

      units = ["prometheus.service", "prometheus-node-exporter.service", "alertmanager.service", "ntfy-sh.service", "auditd.service"]

      def invocations():
          return machine.succeed("systemctl show -p InvocationID --value " + " ".join(units)).split()

      machine.wait_for_unit("multi-user.target")
      machine.wait_for_unit("auditd.service")
      # mimir's tailnet address, where Alertmanager and ntfy listen (they retry until it exists).
      machine.succeed("ip addr add ${ip}/32 dev lo")
      machine.wait_for_unit("prometheus.service")
      machine.wait_until_succeeds("curl -sf http://${ip}:${toString fleet.alertmanagerPort}/-/ready", timeout=120)
      machine.wait_until_succeeds("curl -sf http://${ip}:${toString fleet.ntfyPort}/v1/health", timeout=120)
      machine.wait_until_succeeds("curl -sf http://127.0.0.1:9001/api/v1/alertmanagers | jq -e '.data.activeAlertmanagers | length == 1'", timeout=120)
      print(machine.succeed("auditctl -l"))
      modes = machine.succeed("stat -c '%a %U %G' /var/log/audit /var/log/audit/audit.log")

      with subtest("without the feature there is no vaudit"):
          machine.fail("systemctl is-active vaudit.service")
          machine.fail(f"test -e {prom}")

      before = invocations()

      with subtest("a live switch in starts vaudit, and restarts nothing else"):
          machine.succeed("${base}/specialisation/vaudit/bin/switch-to-configuration test")
          machine.wait_for_unit("vaudit.service")
          machine.wait_until_succeeds(f"grep -qx 'vaudit_source_up{{source=\"audit_log\"}} 1' {prom}", timeout=120)
          machine.wait_until_succeeds(f"grep -qx 'vaudit_source_up{{source=\"journal\"}} 1' {prom}", timeout=60)
          t.assertEqual(invocations(), before)
          print(machine.succeed("journalctl -u vaudit --no-pager"))

      with subtest("least privilege: a dynamic user, one capability, a namespace with the log and little else"):
          t.assertEqual(machine.succeed("systemctl show -p User --value vaudit").strip(), "vaudit")
          pid = machine.succeed("systemctl show -p MainPID --value vaudit").strip()
          status = machine.succeed(f"cat /proc/{pid}/status")
          uid = [l for l in status.splitlines() if l.startswith("Uid:")][0].split()[1]
          assert uid != "0", status
          # CAP_DAC_READ_SEARCH is capability 2: bit 0x4, effective, bounding and ambient.
          for field in ["CapEff:", "CapBnd:", "CapAmb:"]:
              value = [l for l in status.splitlines() if l.startswith(field)][0].split()[1]
              t.assertEqual(int(value, 16), 4, field)
          root = f"/proc/{pid}/root"
          t.assertEqual(sorted(machine.succeed(f"ls {root}/etc").split()), ["group", "machine-id", "passwd"])
          machine.succeed(f"test -r {root}/var/log/audit/audit.log")
          machine.succeed(f"test -d {root}/var/log/journal")
          for hidden in ["/etc/shadow", "/etc/ssh", "/var/lib/nixos", "/var/lib/prometheus2", "/run/wrappers", "/root/.bashrc", "/nix/var/nix/db"]:
              machine.fail(f"test -e {root}{hidden}")
          # The STIG's modes on the log are what they were (V-268111 to V-268114).
          t.assertEqual(machine.succeed("stat -c '%a %U %G' /var/log/audit /var/log/audit/audit.log"), modes)
          t.assertEqual(modes.split(), ["700", "root", "root", "600", "root", "root"])

      with subtest("as the vaudit user: the capability is what reads the log"):
          as_vaudit = "systemd-run --wait --pipe --quiet -p DynamicUser=yes -p User=vaudit -p Group=vaudit"
          machine.fail(f"{as_vaudit} head -c1 /var/log/audit/audit.log")
          machine.succeed(f"{as_vaudit} -p AmbientCapabilities=CAP_DAC_READ_SEARCH head -c1 /var/log/audit/audit.log")
          # ... and it cannot write what it reads.
          machine.fail(f"{as_vaudit} -p AmbientCapabilities=CAP_DAC_READ_SEARCH sh -c 'echo x >> /var/log/audit/audit.log'")

      with subtest("a logged-in user's events are counted per key, per control, by name"):
          # A login sets the loginuid; the base-safe rules match auid>=1000. setpriv keeps it
          # (no PAM), and the loginuid can be set once from unset under loginuid-immutable.
          machine.succeed(
              "sh -c 'echo 1000 > /proc/self/loginuid && exec ${pkgs.util-linux}/bin/setpriv --reuid=1000 --regid=100 --init-groups sh -c \""
              "cd /tmp && touch vaudit-a && chmod 600 vaudit-a && rm vaudit-a; cat /etc/shadow; /run/wrappers/bin/sudo -n true; true\"'"
          )
          machine.wait_until_succeeds(f"jq -e '.today.keys[] | select(.key == \"delete\" and .events > 0)' {dir}/vaudit.json", timeout=60)
          machine.wait_until_succeeds(f"jq -e '.today.keys[] | select(.key == \"execpriv\" and .events > 0)' {dir}/vaudit.json", timeout=60)
          assert key("perm_mod")["events"] > 0, summary()
          assert key("access")["failures"] > 0, summary()
          t.assertEqual(key("delete")["controls"], ["V-268095"])
          controls = {c["control"]: c for c in summary()["today"]["controls"]}
          assert controls["V-268098"]["failures"] > 0, controls
          assert metric('vaudit_events_total{key="delete"}') > 0
          assert metric('vaudit_failures_total{key="access"}') > 0
          # The day's report names the user; vaudit.json does not.
          day = summary()["today"]["day"]
          report = machine.succeed(f"cat /var/lib/vaudit/reports/{day}.md")
          print(report)
          assert "alice" in report, report
          assert "alice" not in machine.succeed(f"cat {dir}/vaudit.json")
          machine.succeed(f"jq -e '.keys[] | select(.key == \"delete\") | .top_users[0].name == \"alice\"' /var/lib/vaudit/reports/{day}.json")
          t.assertEqual(machine.succeed("stat -c '%a' /var/lib/private/vaudit").strip(), "700")

      with subtest("a kernel backlog message raises the counter, and the alert reaches ntfy"):
          machine.succeed("echo 'audit: backlog limit exceeded' > /dev/kmsg")
          # The journal as vaudit's mount namespace shows it.
          pid = machine.succeed("systemctl show -p MainPID --value vaudit").strip()
          machine.wait_until_succeeds(f"nsenter -t {pid} -m ${pkgs.systemd}/bin/journalctl --no-pager -q -g 'backlog limit' _TRANSPORT=kernel | grep -F 'backlog limit exceeded'", timeout=30)
          machine.wait_until_succeeds(f"grep -qx 'vaudit_kernel_messages_total{{kind=\"backlog\"}} 1' {prom}", timeout=60)
          machine.wait_until_succeeds(
              "curl -sf http://127.0.0.1:9001/api/v1/alerts"
              " | jq -e '.data.alerts[] | select(.labels.alertname == \"VauditRecordsLost\" and .state == \"firing\")'",
              timeout=120,
          )
          # Alertmanager waits group_wait (30s) before the first notification.
          machine.wait_until_succeeds(
              "curl -sf 'http://${ip}:${toString fleet.ntfyPort}/fleet-alerts/json?poll=1' | grep -F VauditRecordsLost",
              timeout=240,
          )

      with subtest("a restart counts nothing twice"):
          deleted = metric('vaudit_events_total{key="delete"}')
          backlog = metric('vaudit_kernel_messages_total{kind="backlog"}')
          machine.succeed("systemctl restart vaudit")
          machine.wait_until_succeeds(f"test $(stat -c %Y {prom}) -gt $(($(date +%s) - 3))", timeout=60)
          machine.sleep(6)
          t.assertEqual(metric('vaudit_events_total{key="delete"}'), deleted)
          t.assertEqual(metric('vaudit_kernel_messages_total{kind="backlog"}'), backlog)

      with subtest("a live switch out stops vaudit, removes its files, and restarts nothing else"):
          machine.succeed("${base}/bin/switch-to-configuration test")
          machine.fail("systemctl is-active vaudit.service")
          machine.fail(f"test -e {prom}")
          machine.fail(f"test -e {dir}/vaudit.json")
          t.assertEqual(invocations(), before)
    '';
  }
