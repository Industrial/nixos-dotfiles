# vposture (rust/tools/vposture, GH-347, GH-351): the host's security scorecard, as
# node_exporter's textfile vposture.prom and both halves' cards in vposture.json, every
# `interval`.
#
#   declared  this host's facts (lib/posture.nix), rendered into the store at build time
#             and scored by the same function CI gates (bin/ci/posture)
#   observed  Secure Boot and TPM state, the kernel command line against the declared
#             parameters, ssh-audit against the host's own sshd over loopback (#350), the
#             listening sockets against this host's allowlist in common/fleet.nix (#351),
#             and vci's CVE counts from its summary.json (#345): the file on the scan host,
#             elsewhere fetched from the scan host's vcache over the tailnet (#673)
#
# Runs as its own static user `vposture` in the prometheus-textfile group, with no
# capability and no privilege: everything it reads is world-readable (/proc/net/*,
# /proc/cmdline, /etc/passwd, efivarfs, /sys/class/tpm). It shares the host's network
# namespace, because a private one would hide the host's sockets; its own traffic is held
# to loopback (IPAddressDeny=any), which is all ssh-audit needs, plus the scan host's
# tailnet address where the CVE summary is fetched from it. Read-only everywhere but
# the textfile directory; it never talks to the Nix daemon.
#
# Rollback: `features.monitoring.vposture.enable = lib.mkForce false;`.
#
# Probe (no root): grep -E '^vposture_(checks_passed|unlisted_sockets|source_up)' \
#   /var/lib/prometheus-node-exporter-text/vposture.prom
{
  config,
  lib,
  pkgs,
  settings,
  ...
}: let
  cfg = config.features.monitoring.vposture;
  vposture = pkgs.callPackage ../../../rust/tools/vposture/default.nix {};
  posture = import ../../../lib/posture.nix {inherit lib;};
  textfileDir = "/var/lib/prometheus-node-exporter-text";
  inherit (config.networking) hostName;
  ssh = config.services.openssh;

  # The STIG report's summary, where the STIG module is part of this system.
  stigSummary =
    if config.security ? stig
    then
      (import ../../security/stig/lib/report.nix {
        inherit pkgs lib config;
      }).passthru.summary
    else null;

  facts = pkgs.writeText "vposture-facts-${hostName}.json" (builtins.toJSON (posture.facts {
    inherit config hostName stigSummary;
    inherit (cfg) exposure;
    operator = settings.username;
  }));

  vciScans = lib.attrByPath ["features" "nix" "vci" "scan" "enable"] false config;

  # Every other fleet host reads its counts from the scan host's vcache (#673), which
  # serves vci's main-<host>.json over the tailnet: the cache host (common/fleet.nix
  # `isCacheIn`), where vci runs (profiles/base.nix).
  fleet = import ../../../common/fleet.nix;
  scanHost = lib.findFirst (n: n != hostName && fleet.isCacheIn fleet.hosts n) null fleet.order;
  scanUrl =
    if fleet.hosts ? ${hostName} && scanHost != null
    then "http://${fleet.hosts.${scanHost}.tailscaleIp}:${toString fleet.cachePort}/vci/scan/main-${hostName}.json"
    else null;
  fetched = cfg.cveSummary != null && lib.hasPrefix "http" cfg.cveSummary;
  # The one address besides loopback the unit may talk to, when it fetches.
  fetchAddress = let
    m = builtins.match "https?://([^:/]+).*" cfg.cveSummary;
  in
    if fetched && m != null
    then builtins.head m
    else null;
in {
  imports = [../textfile-collector.nix];

  options.features.monitoring.vposture = {
    interval = lib.mkOption {
      type = lib.types.strMatching "[0-9]+[smh]?";
      default = "10m";
      description = "How often the observed half is read and both files are written.";
    };
    exposure = lib.mkOption {
      type = lib.types.nullOr (lib.types.listOf lib.types.attrs);
      default = null;
      description = ''
        The exposure allowlist, in common/fleet.nix's shape. null: this host's entries
        there (none for a host that has no `exposure`).'';
    };
    cveSummary = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default =
        if vciScans
        then "/var/lib/vci/scan/main-${hostName}.json"
        else scanUrl;
      defaultText = lib.literalExpression ''"/var/lib/vci/scan/main-''${hostName}.json" where vci scans; elsewhere, for a fleet host, the scan host's vcache URL for it; else null'';
      description = ''
        vci's summary.json (schema 1) for this host, read for the CVE counts: a file, or an
        http:// URL fetched with curl each run (the unit may then reach that one address).'';
    };
    leakReport = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default =
        if lib.attrByPath ["features" "security" "vleak" "enable"] false config
        then "${textfileDir}/vleak.json"
        else null;
      defaultText = lib.literalExpression ''"/var/lib/prometheus-node-exporter-text/vleak.json" where features.security.vleak runs; else null'';
      description = "vleak's report (#367), read for the store's open credential findings (`store.credential_leaks`).";
    };
  };

  config = {
    environment.systemPackages = [vposture];

    # The vposture account and group are Voltaic's (#457): rust/tools/nixos-users.
    users = (import ../../nixos/users/voltaic.nix).fragments.vposture;

    systemd.services.vposture = {
      description = "vposture: the host's security scorecard, into node_exporter";
      wantedBy = ["multi-user.target"];
      after = ["systemd-tmpfiles-setup.service" "sshd.service"];
      serviceConfig = {
        Type = "simple";
        ExecStart = lib.escapeShellArgs ([
            "${vposture}/bin/vposture"
            "observed"
            "--facts"
            "${facts}"
            "--textfile-dir"
            textfileDir
            "--interval"
            cfg.interval
          ]
          ++ lib.optionals ssh.enable ["--ssh-audit" "${pkgs.ssh-audit}/bin/ssh-audit" "--ssh-port" (toString (builtins.head ssh.ports))]
          ++ lib.optionals (cfg.cveSummary != null) ["--cve-summary" cfg.cveSummary]
          ++ lib.optionals (cfg.leakReport != null) ["--leak-report" cfg.leakReport]
          ++ lib.optionals fetched ["--curl" "${pkgs.curl}/bin/curl"]);
        # A host switched out of vposture exports nothing stale.
        ExecStopPost = "${pkgs.coreutils}/bin/rm -f ${textfileDir}/vposture.prom ${textfileDir}/vposture.json";
        Restart = "always";
        RestartSec = "30s";
        User = "vposture";
        Group = "vposture";
        SupplementaryGroups = ["prometheus-textfile"];
        UMask = "0022";
        Nice = 10;
        ProtectSystem = "strict";
        ReadWritePaths = [textfileDir];
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        # The host's sockets are only visible from the host's network namespace.
        PrivateNetwork = false;
        IPAddressDeny = "any";
        IPAddressAllow = ["localhost"] ++ lib.optional (fetchAddress != null) fetchAddress;
        RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_UNIX"];
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        ProtectClock = true;
        ProtectHostname = true;
        NoNewPrivileges = true;
        RestrictSUIDSGID = true;
        RestrictNamespaces = true;
        RestrictRealtime = true;
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        SystemCallArchitectures = "native";
        CapabilityBoundingSet = "";
      };
    };
  };
}
