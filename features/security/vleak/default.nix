# vleak (rust/tools/vleak, #367): the world-readable Nix store scanned for credentials.
#
# Why: /nix/store is readable by every local user by design, so a credential that lands
# in it is exposed to all of them. #266 was one: a `path:` flake evaluation copied a
# working tree, `.git` and the Claude login included, into the store, where it sat for two
# days. `bin/ci/flake-refs` blocks that one cause; vleak catches the next one, whatever it is.
#
# What: gitleaks' own default rules (data, from the gitleaks nixpkgs pins: private keys,
# age keys, GitHub / Anthropic / AWS / ... tokens) plus vleak's overlay
# (rust/tools/vleak/rules/vleak.toml: `.git` directories, `.env` files, the Claude login,
# gh's token, ssh and age key files, sops plaintext, Tailscale keys). A finding is the
# store path, the file in it, the rule and a 12-hex-digit SHA-256 prefix of the match:
# never the secret, in the report, the metrics or the journal.
#
# How: a service of its own static user `vleak`, no capability, no privilege. It reads
# the store and the store database directly (both world-readable; never the daemon
# socket). Incremental: store paths are immutable and the database numbers them in
# registration order, so each pass scans only the paths registered since the last
# (`/var/lib/vleak/state.sqlite`), up to `budget` bytes of narSize per pass, every
# `interval` (an id_effect Schedule). A change of rules rescans the store. The budget:
# Nice 19, the idle I/O class, two files in memory at a time (`jobs`) of at most
# `maxFile` each, and `memoryMax` on the unit, so a pass never pressures the host.
#
# Allowlist: common/ci/vleak-allowlist.json, as vci's CVE allowlist: each entry a rule,
# a path regex (without the store hash), optionally the finding's hash prefix, a reason
# and an expiry. An expired entry counts as open again.
#
# Output (node_exporter's textfile directory): vleak.prom (vleak_findings_open,
# vleak_findings{rule}, vleak_paths_pending, ...) and vleak.json (every finding, judged).
# vposture reads vleak.json's open count as its `store.credential_leaks` check.
#
# Rollback: `features.security.vleak.enable = lib.mkForce false;` (the unit goes; the
# state stays in /var/lib/vleak and is reused when it comes back).
#
# Probe (no root): grep -E '^vleak_(findings_open|paths_pending|last_run)' \
#   /var/lib/prometheus-node-exporter-text/vleak.prom
{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib) mkOption types;
  cfg = config.features.security.vleak;
  vleak = pkgs.callPackage ../../../rust/tools/vleak/default.nix {};
  textfileDir = "/var/lib/prometheus-node-exporter-text";
  stateDir = "/var/lib/vleak";
  # A pass is at most `interval` apart; two of them missed is stale.
  maxAge = 3 * 3600;
in {
  imports = [
    ../../../common/vhealth-probes.nix
    ../../monitoring/textfile-collector.nix
  ];

  options.features.security.vleak = {
    package = mkOption {
      type = types.package;
      default = vleak;
      defaultText = lib.literalExpression "pkgs.callPackage rust/tools/vleak {}";
      description = "vleak.";
    };
    interval = mkOption {
      type = types.strMatching "[0-9]+[smhd]?";
      default = "10m";
      description = "Time between the end of one pass and the start of the next.";
    };
    budget = mkOption {
      type = types.strMatching "[0-9]+[KMGT]?";
      default = "16G";
      description = "narSize scanned per pass at most (always at least one path), so a pass stays short; the first pass over a full store is spread over many.";
    };
    jobs = mkOption {
      type = types.ints.positive;
      default = 2;
      description = "Store paths scanned at a time (each holds one file of at most maxFile).";
    };
    maxFile = mkOption {
      type = types.strMatching "[0-9]+[KMGT]?";
      default = "16M";
      description = "Files larger than this are matched by path rules only, never read.";
    };
    memoryMax = mkOption {
      type = types.str;
      default = "1G";
      description = "The unit's MemoryMax (MemoryHigh is three quarters of it).";
    };
    allowlist = mkOption {
      type = types.path;
      default = ../../../common/ci/vleak-allowlist.json;
      description = "Accepted findings, each with a reason and an expiry (schema 1).";
    };
  };

  config = {
    environment.systemPackages = [cfg.package];

    # The vleak account and group are Voltaic's (#457): rust/tools/nixos-users.
    users = (import ../../nixos/users/voltaic.nix).fragments.vleak;

    features.nix.vhealth.probes.vleak-metrics = {
      type = "file";
      path = "${textfileDir}/vleak.prom";
      inherit maxAge;
      critical = false;
      description = "vleak's textfile metrics are at most three hours old";
    };

    systemd.services.vleak = {
      description = "vleak: the Nix store scanned for credentials";
      wantedBy = ["multi-user.target"];
      after = ["local-fs.target" "systemd-tmpfiles-setup.service"];
      serviceConfig = {
        Type = "simple";
        ExecStart = lib.escapeShellArgs [
          (lib.getExe cfg.package)
          "scan"
          "--state"
          "${stateDir}/state.sqlite"
          "--db"
          "/nix/var/nix/db/db.sqlite"
          "--allowlist"
          "${cfg.allowlist}"
          "--budget"
          cfg.budget
          "--jobs"
          (toString cfg.jobs)
          "--max-file"
          cfg.maxFile
          "--interval"
          cfg.interval
          "--textfile-dir"
          textfileDir
          "--report"
          "${textfileDir}/vleak.json"
        ];
        # A host switched out of vleak exports nothing stale.
        ExecStopPost = "${pkgs.coreutils}/bin/rm -f ${textfileDir}/vleak.prom ${textfileDir}/vleak.json";
        Restart = "on-failure";
        RestartSec = "1min";

        User = "vleak";
        Group = "vleak";
        SupplementaryGroups = ["prometheus-textfile"];
        # The state holds paths, rule ids and hash prefixes, never a secret: readable,
        # so vci's check (`vleak paths --state`) reuses what the store pass scanned.
        StateDirectory = "vleak";
        StateDirectoryMode = "0755";
        UMask = "0022";

        Nice = 19;
        IOSchedulingClass = "idle";
        CPUSchedulingPolicy = "batch";
        MemoryMax = cfg.memoryMax;
        MemoryHigh = "75%";

        ProtectSystem = "strict";
        ReadOnlyPaths = ["/nix/store" "/nix/var/nix/db"];
        ReadWritePaths = [textfileDir];
        InaccessiblePaths = ["-/nix/var/nix/daemon-socket"];
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        PrivateNetwork = true;
        ProtectProc = "invisible";
        ProcSubset = "pid";
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        ProtectClock = true;
        ProtectHostname = true;
        NoNewPrivileges = true;
        CapabilityBoundingSet = [""];
        AmbientCapabilities = [""];
        RestrictAddressFamilies = ["AF_UNIX"];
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
