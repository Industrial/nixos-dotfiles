{
  lib,
  settings,
  ...
}: let
  fleet = import ../../../common/fleet.nix;
in {
  # Comprehensive Prometheus monitoring stack
  services = {
    prometheus = {
      enable = true;
      listenAddress = "0.0.0.0";
      port = 9001;

      # #351: a listening socket no allowlist entry names (common/fleet.nix `exposure`),
      # for 15 minutes. Shown in Prometheus and on the Security posture dashboard, and
      # delivered through the alerting host's Alertmanager to ntfy (#672,
      # features/monitoring/alerting). JSON is YAML.
      rules = [
        (builtins.toJSON {
          groups = [
            {
              name = "vposture";
              rules = [
                {
                  alert = "VpostureUnlistedSocket";
                  expr = "vposture_unlisted_sockets > 0";
                  for = "15m";
                  labels.severity = "warning";
                  annotations = {
                    summary = "{{ $labels.host }}: {{ $value }} listening socket(s) not in the exposure allowlist";
                    description = "vposture_unlisted on {{ $labels.host }} names them. Close the socket, or add an entry with an owner and a reason to the host's exposure in common/fleet.nix.";
                  };
                }
              ];
            }
            # #376: vci's build provenance did not verify before a switch. Warn mode deploys
            # anyway (the alert is the signal); enforce mode refused it, and the host kept its
            # generation until someone looks.
            {
              name = "vattest";
              rules = [
                {
                  alert = "VdeployAttestationFailed";
                  expr = "increase(vdeploy_attest_failures_total[1h]) > 0";
                  labels.severity = "warning";
                  annotations = {
                    summary = "{{ $labels.host }}: vdeploy found a missing or invalid build-provenance record";
                    description = "journalctl -u vdeploy -o cat | grep attestation on {{ $labels.host }} says why; plan.json's `attestation` holds the verdict. Check vci and vcache on the cache host (/var/lib/vci/vattest).";
                  };
                }
                {
                  alert = "VdeployAttestationRefused";
                  expr = "increase(vdeploy_attest_refused_total[1h]) > 0";
                  labels.severity = "critical";
                  annotations = {
                    summary = "{{ $labels.host }}: vdeploy refused a deploy, its build provenance did not verify";
                    description = "The host keeps its current generation. The rollback to warn-only is features.nix.vdeploy.attest.mode = lib.mkForce \"warn\" on the host (ADR-0014).";
                  };
                }
              ];
            }
            # #375: integrity. vfim (features/security/vfim) is STIG V-268153's monitor: a
            # file outside the store that differs from the signed baseline, or a baseline
            # whose signature fails, notifies at once (no `for`: a pass is hourly and its
            # result stands until the next). vverify (features/nix/vverify) is the store's.
            {
              name = "integrity";
              rules = [
                {
                  alert = "VfimBaselineChanged";
                  expr = "vfim_files_changed + vfim_files_added + vfim_files_removed > 0";
                  labels.severity = "critical";
                  annotations = {
                    summary = "{{ $labels.host }}: {{ $value }} path(s) outside the store differ from the integrity baseline";
                    description = "/var/lib/prometheus-node-exporter-text/vfim.json on {{ $labels.host }} names them and what differs. A deploy takes a new baseline by itself; anything else is an unauthorised change (STIG V-268153). Investigate, then `systemctl start vfim-accept` to accept it.";
                  };
                }
                {
                  alert = "VfimBaselineUntrusted";
                  expr = "vfim_baseline_trusted == 0";
                  labels.severity = "critical";
                  annotations = {
                    summary = "{{ $labels.host }}: vfim's integrity baseline fails its signature check";
                    description = "The baseline in /var/lib/private/vfim on {{ $labels.host }} was changed without the host's vfim key, or the key was replaced. Investigate, then `systemctl start vfim-accept` to take a new one.";
                  };
                }
                {
                  alert = "VverifyStoreFault";
                  expr = "vverify_paths_corrupt + vverify_paths_missing + vverify_paths_unreadable > 0";
                  labels.severity = "critical";
                  annotations = {
                    summary = "{{ $labels.host }}: {{ $value }} Nix store path(s) corrupt, missing or unreadable";
                    description = "/var/lib/prometheus-node-exporter-text/vverify.json on {{ $labels.host }} names them. `nix store repair` re-fetches a corrupt path from a substituter.";
                  };
                }
              ];
            }
            # #403: the audit trail itself (features/security/vaudit). Records the kernel
            # could not deliver, auditd's disk space notices (STIG V-268101 to V-268106:
            # their `syslog` action reaches a person here), a log vaudit cannot read, and
            # records rotated away before vaudit read them. The counters persist across
            # vaudit's restarts, so increase() sees each message once.
            {
              name = "audit";
              rules = [
                {
                  alert = "VauditRecordsLost";
                  expr = ''increase(vaudit_kernel_messages_total{kind=~"lost|backlog|rate_limit"}[1h]) > 0'';
                  labels.severity = "critical";
                  annotations = {
                    summary = "{{ $labels.host }}: the kernel reported {{ $labels.kind }} audit records in the last hour";
                    description = "Audit records were dropped or delayed on {{ $labels.host }} (STIG V-268093: the backlog). `journalctl -k -g audit` there shows the messages; the day's vaudit report marks the day.";
                  };
                }
                {
                  alert = "VauditSpaceLow";
                  expr = ''increase(vaudit_kernel_messages_total{kind=~"space|disk_error"}[1h]) > 0'';
                  labels.severity = "critical";
                  annotations = {
                    summary = "{{ $labels.host }}: auditd reported {{ $labels.kind }} on its log partition";
                    description = "auditd's space_left / admin_space_left / disk action fired on {{ $labels.host }} (STIG V-268101 to V-268106). Free space on /var/log/audit's filesystem before auditd stops recording.";
                  };
                }
                {
                  alert = "VauditSourceDown";
                  expr = ''vaudit_source_up{source="audit_log"} == 0'';
                  for = "15m";
                  labels.severity = "critical";
                  annotations = {
                    summary = "{{ $labels.host }}: vaudit cannot read auditd's log";
                    description = "`journalctl -u vaudit` on {{ $labels.host }} says why. Without it there is no audit evidence for the day.";
                  };
                }
                {
                  alert = "VauditGap";
                  expr = "increase(vaudit_gaps_total[1h]) > 0";
                  labels.severity = "warning";
                  annotations = {
                    summary = "{{ $labels.host }}: audit records were rotated away before vaudit read them";
                    description = "auditd rotated its log faster than vaudit's interval on {{ $labels.host }}; the day's report is marked partial. Shorten features.security.vaudit.interval or raise auditd's max_log_file.";
                  };
                }
              ];
            }
            # #368: the secrets' lifecycle (features/security/vsecrets). A secret in
            # secrets/shared.json is reported by every host that decrypts it: the rotation
            # alerts aggregate by file and secret, so it is one alert, not one per host.
            {
              name = "secrets";
              rules = [
                {
                  alert = "SecretRotationDue";
                  expr = "(min by (file, secret) (vsecrets_secret_rotation_due_timestamp_seconds) - time()) / 86400 < 30 unless on (file, secret) (max by (file, secret) (vsecrets_secret_overdue) == 1)";
                  labels.severity = "warning";
                  annotations = {
                    summary = "{{ $labels.secret }} ({{ $labels.file }}) is due for rotation or expires in {{ $value | humanize }} day(s)";
                    description = "Rotate it (docs/runbooks/secrets.md), then set `rotated` in the lifecycle file next to it (secrets/<file>.lifecycle.nix). `vsecrets report --manifest /etc/vsecrets/manifest.json` shows every due date.";
                  };
                }
                {
                  alert = "SecretRotationOverdue";
                  expr = "max by (file, secret) (vsecrets_secret_overdue) == 1";
                  labels.severity = "critical";
                  annotations = {
                    summary = "{{ $labels.secret }} ({{ $labels.file }}) is past its rotation date or expiry";
                    description = "Rotate it now (docs/runbooks/secrets.md), then set `rotated` in secrets/<file>.lifecycle.nix.";
                  };
                }
                {
                  alert = "SecretAccessMismatch";
                  expr = "vsecrets_secret_access_mismatch == 1";
                  labels.severity = "critical";
                  annotations = {
                    summary = "{{ $labels.host }}: who can read {{ $labels.secret }} differs from its declared readers";
                    description = "/var/lib/prometheus-node-exporter-text/vsecrets.json on {{ $labels.host }} lists `readers` (from the sops-nix owner, group and mode and the systemd wiring) against `declared_readers`. Fix the wiring, or the declaration in secrets/<file>.lifecycle.nix.";
                  };
                }
                {
                  alert = "SecretLifecycleUndeclared";
                  expr = "vsecrets_secrets_undeclared + vsecrets_secrets_stale + vsecrets_secrets_invalid > 0";
                  labels.severity = "warning";
                  annotations = {
                    summary = "{{ $labels.host }}: {{ $value }} secret(s) with no, a stale or a malformed lifecycle declaration";
                    description = "/var/lib/prometheus-node-exporter-text/vsecrets.json on {{ $labels.host }} names them (status undeclared, stale or invalid). CI (secrets/lifecycle.assay.nix) refuses the same.";
                  };
                }
              ];
            }
          ];
        })
      ];

      # Every monitoring host's alerts go to the one Alertmanager (#672), which delivers
      # them; it de-duplicates the same alert from two Prometheus servers.
      alertmanagers = lib.optional (fleet.alertingHost != null) {
        static_configs = [{targets = ["${fleet.hosts.${fleet.alertingHost}.tailscaleIp}:${toString fleet.alertmanagerPort}"];}];
      };

      # Scrape configurations
      scrapeConfigs = [
        {
          job_name = "nodes";
          scrape_interval = "1s";
          # Explicit host labels so dashboards legend by fleet hostname
          # instead of raw instance addresses. Local host uses 0.0.0.0,
          # remote hosts use their hostnames, in common/fleet.nix order.
          static_configs =
            [
              {
                targets = ["0.0.0.0:9002"];
                labels = {host = settings.hostname;};
              }
            ]
            ++ map (name: {
              targets = ["${name}:9002"];
              labels = {host = name;};
            })
            fleet.order;
        }
      ];
    };
  };
}
