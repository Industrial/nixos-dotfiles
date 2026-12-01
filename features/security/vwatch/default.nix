# vwatch (rust/tools/vwatch, #348): watches the upstream security baselines this
# repository depends on and reports each change once. Deterministic, no LLM, and
# nothing is ever applied.
#
#   stig       DISA's current Anduril NixOS STIG against the vendored XCCDF
#              (features/security/stig/data): its release, its sha256, and the
#              controls added, removed and changed
#   openssh    the newest OpenSSH portable release against the host's own sshd
#   github     tracked upstreams: lanzaboote and sbomnix releases against their pins
#              (flake.lock's ref, nixpkgs' version), microvm.nix tags, and commit
#              activity on Anduril's Nix repositories (one rolling issue each)
#
# A service of its own user `vwatch`, checking hourly (an id_effect Schedule) and
# reading every source once a day (`last-ok.at`, so a deploy does not re-read). Each
# fetch is curl, retried on a bounded Schedule; a source that is still down is
# `vwatch_source_up{source} 0` in node_exporter's vwatch.prom and is retried at the
# next hourly check, never reported as "no change". Findings are Markdown files in
# /var/lib/vwatch/findings/<source>/.
#
# Issues (`issues.enable`, OFF by default): each finding becomes one GitHub issue
# labelled `security` and `automated`, found again by its marker line and updated in
# place, never duplicated. It files with vci's minted installation token
# (/run/vci-token/token, group vci), which needs the vbump app's private key on the host
# and the app granted "Issues: write" (#608, Tom's). Until then the findings stay local.
# No personal token is ever used.
#
# Rollback: `features.security.vwatch.enable = lib.mkForce false;`.
#
# Probe (no root): grep '^vwatch_' /var/lib/prometheus-node-exporter-text/vwatch.prom;
#   ls /var/lib/vwatch/findings/*/
{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib) mkOption types;
  cfg = config.features.security.vwatch;
  vwatch = pkgs.callPackage ../../../rust/tools/vwatch/default.nix {};
  inherit (config.features.nix) vci;
  textfileDir = "/var/lib/prometheus-node-exporter-text";
  stateDir = "/var/lib/vwatch";
  tokenFile = "/run/vci-token/token";

  # What we have: read from the repository at evaluation time, never fetched.
  lock = builtins.fromJSON (builtins.readFile ../../../flake.lock);
  lanzabooteRef = lock.nodes.lanzaboote.original.ref or null;

  upstream = repo: watch: pinned: {inherit repo watch pinned;};

  settings = {
    curl = lib.getExe pkgs.curl;
    unzip = lib.getExe pkgs.unzip;
    stig = {
      # The file lib/parse-xccdf.nix parses (its xmlPath); vwatch.assay.nix checks they agree.
      vendored = "${cfg.stig.vendored}";
      inherit (cfg.stig) base;
      name = "Anduril_NixOS";
    };
    openssh = {
      pinned = config.services.openssh.package.version;
      listing = cfg.opensshListing;
      notes = "https://www.openssh.com/releasenotes.html";
    };
    github = {
      api = cfg.githubApi;
      web = "https://github.com";
      upstreams =
        [
          (upstream "nix-community/lanzaboote" "release" lanzabooteRef)
          (upstream "tiiuae/sbomnix" "release" pkgs.sbomnix.version)
          # Tracks main (no ref in flake.lock): new tags are counted from the first run.
          (upstream "microvm-nix/microvm.nix" "tag" null)
        ]
        ++ map (repo: upstream repo "activity" null) cfg.activity;
    };
    issues =
      if cfg.issues.enable
      then {
        api = cfg.githubApi;
        inherit (cfg.issues) repo;
        inherit tokenFile;
        labels = ["security" "automated"];
      }
      else null;
  };
  configFile = pkgs.writeText "vwatch.json" (builtins.toJSON settings);
in {
  imports = [../../monitoring/textfile-collector.nix];

  options.features.security.vwatch = {
    settings = mkOption {
      type = types.attrs;
      readOnly = true;
      internal = true;
      default = settings;
      description = "The configuration vwatch is given (written to vwatch.json), for the suites.";
    };
    every = mkOption {
      type = types.strMatching "[0-9]+[smhd]?";
      default = "1d";
      description = "How often every source is read (a day after the last run that read them all).";
    };
    retry = mkOption {
      type = types.strMatching "[0-9]+[smhd]?";
      default = "10s";
      description = "The first retry of a failed fetch (the second is twice that); a fetch that still fails is the source down.";
    };
    opensshListing = mkOption {
      type = types.str;
      default = "https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable/";
      description = "The OpenSSH portable release directory listing.";
    };
    check = mkOption {
      type = types.strMatching "[0-9]+[smhd]?";
      default = "1h";
      description = "How often the daemon checks whether a run is due; a run with a source down is retried then.";
    };
    stig = {
      vendored = mkOption {
        type = types.path;
        default = ../stig/data/Anduril_NixOS_STIG-V1R3.xccdf.xml;
        description = "The vendored XCCDF; upstream's is compared with it.";
      };
      base = mkOption {
        type = types.str;
        default = "https://dl.dod.cyber.mil/wp-content/uploads/stigs/zip";
        description = "Where DISA publishes `U_Anduril_NixOS_V<v>R<r>_STIG.zip`.";
      };
    };
    githubApi = mkOption {
      type = types.str;
      default = "https://api.github.com";
      description = "GitHub's REST API (the VM test points it at a local stub).";
    };
    activity = mkOption {
      type = types.listOf types.str;
      default = ["anduril/jetpack-nixos" "anduril/nixel"];
      description = "Repositories whose default-branch commits are watched, one rolling finding each.";
    };
    issues = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = ''
          File each finding as one GitHub issue (labels `security`, `automated`), updated in
          place. Uses vci's minted token, so it needs `features.nix.vci.statusApp.privateKeyFile`
          and `features.nix.vci.scan.issues` (the app granted "Issues: write", #608).
        '';
      };
      repo = mkOption {
        type = types.str;
        default = "Industrial/nixos-dotfiles";
        description = "The repository issues are filed in.";
      };
    };
  };

  config = {
    assertions = [
      {
        assertion = !cfg.issues.enable || (vci.enable && vci.statusApp.privateKeyFile != null && vci.scan.issues);
        message = "features.security.vwatch.issues files with vci's minted token: it needs features.nix.vci with statusApp.privateKeyFile and scan.issues (the app granted Issues: write, #608).";
      }
    ];

    environment.systemPackages = [vwatch];

    # The vwatch account and group are Voltaic's (#457): rust/tools/nixos-users.
    users = (import ../../nixos/users/voltaic.nix).fragments.vwatch;

    systemd.services.vwatch = {
      description = "vwatch: upstream security baselines (STIG, OpenSSH, tracked upstreams)";
      wantedBy = ["multi-user.target"];
      wants = ["network-online.target"] ++ lib.optional cfg.issues.enable "vci-token.service";
      after = ["network-online.target" "systemd-tmpfiles-setup.service"] ++ lib.optional cfg.issues.enable "vci-token.service";
      serviceConfig = {
        Type = "simple";
        ExecStart = lib.escapeShellArgs [
          (lib.getExe vwatch)
          "--config"
          "${configFile}"
          "--state-dir"
          stateDir
          "--textfile-dir"
          textfileDir
          "--every"
          cfg.every
          "--check"
          cfg.check
          "--retry"
          cfg.retry
        ];
        Restart = "always";
        RestartSec = "60s";
        User = "vwatch";
        Group = "vwatch";
        SupplementaryGroups = ["prometheus-textfile"] ++ lib.optional cfg.issues.enable "vci";
        StateDirectory = "vwatch";
        StateDirectoryMode = "0750";
        UMask = "0022";
        Nice = 10;
        ProtectSystem = "strict";
        ReadWritePaths = [textfileDir];
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        ProtectClock = true;
        ProtectHostname = true;
        NoNewPrivileges = true;
        RestrictSUIDSGID = true;
        RestrictNamespaces = true;
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_UNIX"];
        SystemCallArchitectures = "native";
        CapabilityBoundingSet = "";
        MemoryMax = "256M";
      };
    };
  };
}
