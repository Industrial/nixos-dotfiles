# vfim (#375) under the STIG base-safe profile, switched in and out of a running system by
# way of the STIG control that carries it (V-268153), with the fleet's real alert path: the
# Prometheus rules of features/monitoring/prometheus, the Alertmanager and ntfy of
# features/monitoring/alerting. The VM plays the alerting host (mimir), with mimir's
# tailnet address on its loopback, so both modules run as they do on the fleet.
#
#   nix build .#checks.x86_64-linux.vfim-vm
#
# Covered:
#   1. the system boots without vfim; a live switch into V-268153 (wrapped as a host wraps
#      it) starts vfim, takes a baseline, and restarts no other unit;
#   2. least privilege: a dynamic user `vfim` with CAP_DAC_READ_SEARCH and nothing else; as
#      that user without the capability /etc/shadow is refused, with it it is read; a normal
#      user runs vfim too, and cannot read root's files;
#   3. a tampered /etc file raises vfim_files_changed, Prometheus fires
#      VfimBaselineChanged, and Alertmanager delivers it to ntfy's `fleet-alerts` topic;
#   4. `systemctl start vfim-accept` accepts the change, and the metric clears;
#   5. a live switch back out stops vfim, removes its files, and restarts nothing else;
#   6. the rollback: V-268153 with vfim forced off brings AIDE back, and its check runs.
{pkgs}: let
  inherit (pkgs) lib;
  features = import ../../../lib/features.nix {inherit lib;};
  fleet = import ../../../common/fleet.nix;
  ip = fleet.hosts.mimir.tailscaleIp;
  control = features.feature ../stig/controls/V-268153.nix;
in
  pkgs.testers.runNixOSTest {
    name = "vfim-vm";

    node.specialArgs.settings = {
      username = "alice";
      hostname = "mimir";
    };

    nodes.machine = {...}: {
      imports = [
        ../stig/profiles/base-safe.nix
        # Wrapped, as on a host: the same module (by key) that vfim pulls in below.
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
      environment.systemPackages = [pkgs.curl pkgs.jq];
      virtualisation = {
        cores = 2;
        memorySize = 2048;
      };

      specialisation.vfim.configuration = {
        imports = [control];
        features.security.stig.controls.V-268153.enable = true;
        features.security.vfim.interval = "5s";
      };

      specialisation.aide.configuration = {
        imports = [control];
        features.security.stig.controls.V-268153.enable = true;
        features.security.vfim.enable = lib.mkForce false;
        security.stig.aideMailTo = "root@localhost";
      };
    };

    testScript = {nodes, ...}: let
      base = nodes.machine.system.build.toplevel;
    in ''
      import json

      dir = "/var/lib/prometheus-node-exporter-text"
      prom = f"{dir}/vfim.prom"

      def metric(name):
          for line in machine.succeed(f"cat {prom}").splitlines():
              if line.startswith(name + " "):
                  return float(line.split()[1])
          raise Exception(f"{name} not in {prom}")

      units = ["prometheus.service", "prometheus-node-exporter.service", "alertmanager.service", "ntfy-sh.service"]

      def invocations():
          return machine.succeed("systemctl show -p InvocationID --value " + " ".join(units)).split()

      machine.wait_for_unit("multi-user.target")
      # mimir's tailnet address, where Alertmanager and ntfy listen (they retry until it exists).
      machine.succeed("ip addr add ${ip}/32 dev lo")
      machine.wait_for_unit("prometheus.service")
      machine.wait_until_succeeds("curl -sf http://${ip}:${toString fleet.alertmanagerPort}/-/ready", timeout=120)
      machine.wait_until_succeeds("curl -sf http://${ip}:${toString fleet.ntfyPort}/v1/health", timeout=120)
      machine.wait_until_succeeds("curl -sf http://127.0.0.1:9001/api/v1/alertmanagers | jq -e '.data.activeAlertmanagers | length == 1'", timeout=120)

      with subtest("without V-268153 there is no vfim"):
          machine.fail("systemctl is-active vfim.service")
          machine.fail(f"test -e {prom}")

      before = invocations()

      with subtest("a live switch into V-268153 starts vfim, and restarts nothing else"):
          machine.succeed("${base}/specialisation/vfim/bin/switch-to-configuration test")
          machine.wait_for_unit("vfim.service")
          machine.wait_until_succeeds(f"grep -q '^vfim_files_total ' {prom}", timeout=120)
          assert metric("vfim_baseline_trusted") == 1
          assert metric("vfim_files_changed") + metric("vfim_files_added") + metric("vfim_files_removed") == 0
          t.assertEqual(invocations(), before)
          machine.fail("systemctl cat stig-aide-check.service")

      with subtest("least privilege: a dynamic user with one capability"):
          t.assertEqual(machine.succeed("systemctl show -p User --value vfim").strip(), "vfim")
          pid = machine.succeed("systemctl show -p MainPID --value vfim").strip()
          status = machine.succeed(f"cat /proc/{pid}/status")
          uid = [l for l in status.splitlines() if l.startswith("Uid:")][0].split()[1]
          assert uid != "0", status
          # CAP_DAC_READ_SEARCH is capability 2: bit 0x4, effective and bounding, nothing else.
          for field in ["CapEff:", "CapBnd:", "CapAmb:"]:
              value = [l for l in status.splitlines() if l.startswith(field)][0].split()[1]
              t.assertEqual(int(value, 16), 4, field)
          # Only a root that does not exist in this VM (no bootloader, no /boot) is unreadable.
          missing = 0 if machine.execute("test -e /boot")[0] == 0 else 1
          t.assertEqual(metric("vfim_files_unreadable"), missing)

      with subtest("as the vfim user: the capability is what reads root's files"):
          as_vfim = "systemd-run --wait --pipe --quiet -p DynamicUser=yes -p User=vfim -p Group=vfim"
          machine.fail(f"{as_vfim} cat /etc/shadow")
          machine.succeed(f"{as_vfim} -p AmbientCapabilities=CAP_DAC_READ_SEARCH cat /etc/shadow > /dev/null")
          # ... and it cannot write what it reads.
          machine.fail(f"{as_vfim} -p AmbientCapabilities=CAP_DAC_READ_SEARCH sh -c 'echo x >> /etc/sudoers'")

      with subtest("as a normal user: vfim runs, reads the metrics, and cannot read root's files"):
          machine.succeed(f"su - alice -c 'cat {prom}' > /dev/null")
          machine.succeed("su - alice -c 'mkdir -p s && vfim --once --state-dir /home/alice/s --report /home/alice/r.json /etc'")
          report = json.loads(machine.succeed("cat /home/alice/r.json"))
          t.assertEqual(report["status"], "initialised")
          assert report["files_unreadable"] > 0, report

      with subtest("a tampered file raises the metric, and the alert reaches ntfy"):
          machine.succeed("echo 'Defaults:root !lecture' >> /etc/sudoers")
          machine.wait_until_succeeds(f"grep -qx 'vfim_files_changed 1' {prom}", timeout=60)
          report = json.loads(machine.succeed(f"cat {dir}/vfim.json"))
          t.assertEqual(report["changed"], [{"path": "/etc/sudoers", "what": "content"}])
          machine.wait_until_succeeds(
              "curl -sf http://127.0.0.1:9001/api/v1/alerts"
              " | jq -e '.data.alerts[] | select(.labels.alertname == \"VfimBaselineChanged\" and .state == \"firing\")'",
              timeout=120,
          )
          # Alertmanager waits group_wait (30s) before the first notification.
          machine.wait_until_succeeds(
              "curl -sf 'http://${ip}:${toString fleet.ntfyPort}/fleet-alerts/json?poll=1' | grep -F VfimBaselineChanged",
              timeout=240,
          )
          print(machine.succeed("curl -sf 'http://${ip}:${toString fleet.ntfyPort}/fleet-alerts/json?poll=1'"))

      with subtest("accepting the change clears it"):
          machine.succeed("systemctl start vfim-accept")
          machine.wait_until_succeeds(f"grep -qx 'vfim_files_changed 0' {prom}", timeout=60)
          assert metric("vfim_baseline_trusted") == 1

      with subtest("a tampered baseline is reported as untrusted"):
          machine.succeed("sed -i 's/sudoers/sudoerz/' /var/lib/private/vfim/baseline")
          machine.wait_until_succeeds(f"grep -qx 'vfim_baseline_trusted 0' {prom}", timeout=60)
          machine.succeed("systemctl start vfim-accept")
          machine.wait_until_succeeds(f"grep -qx 'vfim_baseline_trusted 1' {prom}", timeout=60)

      with subtest("a live switch out stops vfim, removes its files, and restarts nothing else"):
          machine.succeed("${base}/bin/switch-to-configuration test")
          machine.fail("systemctl is-active vfim.service")
          machine.fail(f"test -e {prom}")
          machine.fail(f"test -e {dir}/vfim.json")
          t.assertEqual(invocations(), before)

      with subtest("the rollback: vfim forced off brings AIDE back, and its check runs"):
          machine.succeed("${base}/specialisation/aide/bin/switch-to-configuration test")
          machine.fail("systemctl is-active vfim.service")
          machine.succeed("test -r /etc/aide.conf")
          machine.succeed("systemctl start stig-aide-check.service")
          machine.succeed("test -s /var/lib/aide/aide.db")
          machine.succeed("${base}/bin/switch-to-configuration test")
    '';
  }
