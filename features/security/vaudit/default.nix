# vaudit (rust/tools/vaudit, #403): auditd's log summarised for STIG evidence.
#
#   read     auditd's own log, /var/log/audit/audit.log and its rotations, from where the
#            last pass stopped (inode and offset, so rotation loses nothing that was still
#            there; a position rotated away is a counted gap). The journal is read for
#            the kernel's lost, backlog and rate-limit messages and auditd's disk space
#            notices. It is not the source of the records: on muninn the journal held
#            audit records for 25 minutes of 2026-12-01 and none since (#403).
#   count    per rule key (`-k`) and per STIG control (`controls` below): events,
#            failures, top users (the login uid), executables and syscalls; record types;
#            failed authentications; anomalies (a key new against the prior days, or over
#            3x their mean).
#   publish  every `interval`, on vaudit's own id_effect Schedule: vaudit.prom (node_exporter
#            textfile counters) and vaudit.json (counts only, for vposture's STIG card);
#            one JSON and one Markdown report per UTC day in the evidence store,
#            /var/lib/private/vaudit/reports, bounded by `retentionDays` and
#            `maxStoreBytes`.
#   notify   Prometheus' VauditRecordsLost / VauditSpaceLow / VauditSourceDown / VauditGap
#            (features/monitoring/prometheus) -> Alertmanager -> ntfy `fleet-alerts`
#            (features/monitoring/alerting, #672).
#
# Privilege (docs/runbooks/vaudit.md): the STIG keeps the audit log root's, 0600 in a 0700
# directory (V-268110 to V-268114), and nothing here changes that: no log_group, no ACL.
# vaudit is a DynamicUser with one capability, CAP_DAC_READ_SEARCH, and its mount
# namespace holds nothing for the capability to reach but the audit log and the journal:
# /etc, /var, /run, /srv, /mnt, /media, /opt and /nix/var are empty read-only tmpfs, /home
# and /root are hidden, /boot is inaccessible; bound back in read-only are
# /var/log/audit, the journal directories, /etc/passwd, /etc/group and /etc/machine-id.
# It writes its state directory and the textfile directory only, has no network and no
# other capability. The evidence store is root's to read (/var/lib/private is 0700), like
# the log it is derived from; vaudit.json carries no user and no executable.
#
# Rollback: `features.security.vaudit.enable = lib.mkForce false;` (an addition: it
# replaces nothing).
#
# Probe (no root):
#   systemctl is-active vaudit \
#     && grep -E '^vaudit_(source_up|events_total|kernel_messages_total)' \
#          /var/lib/prometheus-node-exporter-text/vaudit.prom
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.features.security.vaudit;
  vaudit = pkgs.callPackage ../../../rust/tools/vaudit/default.nix {};
  textfileDir = "/var/lib/prometheus-node-exporter-text";
  logDir = "/var/log/audit";
in {
  imports = [
    ../../../common/vhealth-probes.nix
    ../../monitoring/textfile-collector.nix
  ];

  options.features.security.vaudit = {
    interval = lib.mkOption {
      type = lib.types.strMatching "[0-9]+[smhd]?";
      default = "5m";
      description = ''
        How often a pass runs (vaudit's id_effect Schedule). Short enough that, where auditd
        rotates (num_logs of 2 or more), a file is not dropped before it is read.'';
    };
    retentionDays = lib.mkOption {
      type = lib.types.ints.positive;
      default = 400;
      description = "Days of reports the evidence store keeps (a year, and a margin).";
    };
    maxStoreBytes = lib.mkOption {
      type = lib.types.ints.positive;
      default = 64 * 1024 * 1024;
      description = "Bytes the evidence store may hold; the oldest days go first.";
    };
    controls = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      # Every `-k` key the STIG controls under features/security/stig/controls set, and
      # the controls whose rules carry it (checked against the controls' text by
      # default.assay.nix).
      default = {
        execpriv = ["V-268091"];
        privileged-mount = ["V-268094"];
        delete = ["V-268095"];
        module_chng = ["V-268096"];
        services = ["V-268097"];
        access = ["V-268098"];
        perm_mod = ["V-268099" "V-268100" "V-268163"];
        privileged-usermod = ["V-268164"];
        privileged-chage = ["V-268165"];
        logins = ["V-268166"];
        identity = ["V-268167"];
      };
      description = "Audit rule key -> the STIG controls whose rules carry it.";
    };
  };

  config = {
    assertions = [
      {
        assertion = config.security.auditd.enable;
        message = "features.security.vaudit summarises auditd's log: security.auditd.enable must be on (STIG V-268080).";
      }
    ];

    environment.systemPackages = [vaudit];

    features.nix.vhealth.probes.vaudit-metrics = {
      type = "file";
      path = "${textfileDir}/vaudit.prom";
      # Many intervals' worth, and never less than an hour.
      maxAge = 3600;
      critical = false;
      description = "vaudit's textfile metrics are at most an hour old";
    };

    systemd.services.vaudit = {
      description = "vaudit: auditd's log summarised per rule key, for STIG evidence";
      wantedBy = ["multi-user.target"];
      after = ["auditd.service" "systemd-journald.service" "systemd-tmpfiles-setup.service"];
      serviceConfig = {
        Type = "simple";
        ExecStart = lib.escapeShellArgs (
          [
            "${vaudit}/bin/vaudit"
            "--state-dir"
            "/var/lib/vaudit"
            "--log-dir"
            logDir
            "--journalctl"
            "${config.systemd.package}/bin/journalctl"
            "--host"
            config.networking.hostName
            "--textfile-dir"
            textfileDir
            "--interval"
            cfg.interval
            "--retention-days"
            (toString cfg.retentionDays)
            "--max-store-bytes"
            (toString cfg.maxStoreBytes)
          ]
          ++ lib.concatLists (lib.mapAttrsToList (key: ids: ["--control" "${key}=${lib.concatStringsSep "," ids}"]) cfg.controls)
        );
        # A host switched out of vaudit exports nothing stale.
        ExecStopPost = "${pkgs.coreutils}/bin/rm -f ${textfileDir}/vaudit.prom ${textfileDir}/vaudit.json";
        Restart = "always";
        RestartSec = "30s";

        DynamicUser = true;
        User = "vaudit";
        Group = "vaudit";
        StateDirectory = "vaudit";
        StateDirectoryMode = "0700";
        SupplementaryGroups = ["prometheus-textfile"];
        # node_exporter (its own user) reads the textfile output; the state directory is 0700.
        UMask = "0022";

        # Read the audit log, which is root's and 0600; nothing else of root's.
        AmbientCapabilities = ["CAP_DAC_READ_SEARCH"];
        CapabilityBoundingSet = ["CAP_DAC_READ_SEARCH"];
        NoNewPrivileges = true;

        # The capability's reach: empty read-only trees, with the audit log, the journal and
        # the account names bound back in. Nothing else of /etc, /var or /run is there.
        TemporaryFileSystem = ["/etc:ro" "/var:ro" "/run:ro" "/srv:ro" "/mnt:ro" "/media:ro" "/opt:ro" "/nix/var:ro"];
        BindReadOnlyPaths = [logDir "-/var/log/journal" "-/run/log/journal" "/etc/passwd" "/etc/group" "-/etc/machine-id"];
        BindPaths = [textfileDir];
        InaccessiblePaths = ["-/boot" "-/efi"];
        ProtectHome = true;
        ProtectSystem = "strict";

        Nice = 10;
        IOSchedulingClass = "idle";
        # The log is read 8 MiB at a time and the day's name maps are bounded, so this is
        # far more than a pass needs; it stops a fault from taking the host's memory.
        MemoryHigh = "256M";
        MemoryMax = "512M";
        PrivateTmp = true;
        PrivateDevices = true;
        PrivateNetwork = true;
        IPAddressDeny = "any";
        RestrictAddressFamilies = ["AF_UNIX"];
        ProtectProc = "invisible";
        ProcSubset = "pid";
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        ProtectClock = true;
        ProtectHostname = true;
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        SystemCallArchitectures = "native";
        SystemCallFilter = ["@system-service" "~@privileged" "~@resources"];
        SystemCallErrorNumber = "EPERM";
      };
    };
  };
}
