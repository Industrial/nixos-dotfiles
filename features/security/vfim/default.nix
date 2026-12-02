# vfim (rust/tools/vfim, #375): file integrity monitoring for the paths outside the Nix
# store. The STIG's V-268153 ("notify designated personnel if baseline configurations are
# changed in an unauthorized manner") runs on it in place of AIDE: the control imports this
# feature (features/security/stig/controls/V-268153.nix).
#
#   watch    `roots` (default /etc and /boot) and everything under them on the same
#            filesystem, but `exclude`; a file is its NAR hash (nix-store-core), a symlink
#            its target, plus kind, mode and owner. The store is not walked: it is
#            read-only, signature-checked (V-268154) and verified by vverify.
#   baseline signed with the host's ed25519 vfim key, verified before every use, in the
#            state directory /var/lib/private/vfim (0700). A new system generation
#            (/run/current-system moved: a deploy or a rollback) takes a new baseline;
#            otherwise a change stays reported until it is accepted or the next generation.
#   report   vfim.prom (node_exporter textfile) and vfim.json (paths and what differs, no
#            hashes), every `interval` on vfim's own id_effect Schedule, not a timer.
#   notify   Prometheus' VfimBaselineChanged / VfimBaselineUntrusted
#            (features/monitoring/prometheus) -> Alertmanager -> ntfy `fleet-alerts`
#            (features/monitoring/alerting, #672).
#
# Privilege: a DynamicUser with one capability, CAP_DAC_READ_SEARCH, because /etc/shadow,
# the ssh host keys and /boot (vfat, fmask=0077) are root's to read. It reads, it never
# writes outside its state directory and the textfile directory, and it has no network.
# Nothing else of root's: no CAP_DAC_OVERRIDE, no setuid, no other capability in the
# bounding set.
#
# Accepting a reported change (an operator, root):
#   systemctl start vfim-accept
#
# Rollback (V-268153 back to AIDE; the one rollback option, see the control):
#   features.security.vfim.enable = lib.mkForce false;
#   security.stig.aideMailTo = "<address>";
#
# Probe (no root):
#   systemctl is-active vfim \
#     && grep -E '^vfim_(files_(total|changed|added|removed)|baseline_trusted) ' \
#          /var/lib/prometheus-node-exporter-text/vfim.prom
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.features.security.vfim;
  vfim = pkgs.callPackage ../../../rust/tools/vfim/default.nix {};
  textfileDir = "/var/lib/prometheus-node-exporter-text";
  group = "prometheus-textfile";

  args = extra:
    lib.escapeShellArgs (
      ["${vfim}/bin/vfim" "--state-dir" "/var/lib/vfim" "--generation" "/run/current-system" "--textfile-dir" textfileDir "--report" "${textfileDir}/vfim.json"]
      ++ extra
      ++ lib.concatMap (x: ["--exclude" x]) cfg.exclude
      ++ cfg.roots
    );

  # One sandbox for the daemon and the accept unit.
  sandbox = {
    # One dynamic user for both units, so the state directory has one owner.
    DynamicUser = true;
    User = "vfim";
    Group = "vfim";
    StateDirectory = "vfim";
    StateDirectoryMode = "0700";
    SupplementaryGroups = [group];
    # node_exporter (its own user) reads the textfile output; the state directory is 0700.
    UMask = "0022";

    # Read anything, write nothing but the two directories.
    AmbientCapabilities = ["CAP_DAC_READ_SEARCH"];
    CapabilityBoundingSet = ["CAP_DAC_READ_SEARCH"];
    NoNewPrivileges = true;

    Nice = 10;
    IOSchedulingClass = "idle";

    ProtectSystem = "strict";
    ReadWritePaths = [textfileDir];
    ProtectHome = true;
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
in {
  imports = [
    ../../../common/vhealth-probes.nix
    ../../monitoring/textfile-collector.nix
  ];

  options.features.security.vfim = {
    roots = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "/.*");
      default = ["/etc" "/boot"];
      description = "Paths watched, each with everything under it on the same filesystem.";
    };
    exclude = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "/.*");
      default = [
        # Rewritten by the network stack on every link change.
        "/etc/resolv.conf"
        # hwclock's drift record.
        "/etc/adjtime"
        # systemd-boot refreshes its seed on every boot.
        "/boot/loader/random-seed"
      ];
      description = "Paths (and everything under them) that change for benign reasons and are not watched.";
    };
    interval = lib.mkOption {
      type = lib.types.strMatching "[0-9]+[smhdw]?";
      default = "1h";
      description = "How often a pass runs (vfim's id_effect Schedule).";
    };
  };

  config = {
    environment.systemPackages = [vfim];

    features.nix.vhealth.probes.vfim-metrics = {
      type = "file";
      path = "${textfileDir}/vfim.prom";
      # Two intervals' worth at the default, and never less than a day.
      maxAge = 24 * 3600;
      critical = false;
      description = "vfim's textfile metrics are at most a day old";
    };

    systemd.services.vfim = {
      description = "vfim: file integrity of the paths outside the Nix store (STIG V-268153)";
      wantedBy = ["multi-user.target"];
      # After the units that write /etc on a first boot (sshd generates its host keys), so a
      # fresh install does not baseline a half-written /etc.
      after = ["local-fs.target" "systemd-tmpfiles-setup.service" "sshd-keygen.service" "sshd.service"];
      serviceConfig =
        sandbox
        // {
          Type = "simple";
          ExecStart = args ["--interval" cfg.interval];
          # A host switched out of vfim exports nothing stale.
          ExecStopPost = "${pkgs.coreutils}/bin/rm -f ${textfileDir}/vfim.prom ${textfileDir}/vfim.json";
          Restart = "always";
          RestartSec = "30s";
        };
    };

    # An operator accepts what is reported: `systemctl start vfim-accept` takes a new
    # baseline now (root, through systemd; the unit runs in the same sandbox).
    systemd.services.vfim-accept = {
      description = "vfim: accept the reported changes as the new baseline";
      serviceConfig =
        sandbox
        // {
          Type = "oneshot";
          ExecStart = args ["--once" "--accept"];
        };
    };
  };
}
