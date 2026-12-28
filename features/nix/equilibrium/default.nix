# equilibrium (github:Industrial/equilibrium, the `equilibrium` flake input): drives a
# network of repositories to dependency equilibrium. Every `interval` it reads the
# repositories in `repos`, works out which depends on which from their manifests, and
# moves every dependee to its dependencies' latest release: an issue and a pull request
# per update, an LLM agent session on a red pull request, a release after its own merged
# work. docs/runbooks/equilibrium.md has the operator's steps.
#
# Two units, both only while `app.privateKeyFile` is set (null: neither is defined, and a
# warning names the runbook step; equilibrium never runs without the app's credential):
#
#   equilibrium-token  rust/tools/vci's vci-token with `--wide`: reads the vbump GitHub
#                      App's private key (`app.appId`) through LoadCredential, finds the
#                      app's installation through `app.installationRepo`, and every
#                      `app.every` mints an installation token NOT narrowed to a repository
#                      or a permission: the app's own permissions on every repository the
#                      app is installed on (the fleet manages many small repositories).
#                      It writes /run/equilibrium-token/token (equilibrium-token:equilibrium,
#                      0440). Its own static user (features/nixos/users/voltaic.nix,
#                      fragment `equilibrium-token`); the key is never readable by the
#                      operator.
#   equilibrium        `equilibrium watch --config <generated TOML>` as the operator
#                      (`user`, default settings.username), so the LLM agent (`agent.command`,
#                      default: `claude -p` with a configuration of its own, see agentSettings) runs with the operator's Claude Code
#                      login. HOME is the operator's, PATH reaches the operator's profiles
#                      (claude, gh, git, curl, nix, cargo), with gh, git, curl, nix and
#                      cargo appended as a fallback. The TOML's `[github] token_file` is the
#                      minted token (re-read at every gh/git call); the unit joins group
#                      `equilibrium` to read it. Its cache of bare mirrors and work trees is
#                      /var/cache/equilibrium (CacheDirectory, owned by the operator;
#                      deleting it loses nothing). SIGTERM ends a pass cleanly with 130.
#
# Options: enable; package (the flake input's packages.<system>.default); user; interval
# ("30m"); repos (github, ignore, release, manifests, split); agent (command,
# maxAttempts, concurrency (1), timeout); memoryMax ("8G", the unit's cgroup cap over
# the agent sessions and their builds); limits (observe, jobs, git, maxWait; unset keys
# keep equilibrium's defaults); app.appId ("5886494", vbump-nixos-dotfiles),
# app.installationRepo ("Industrial/equilibrium"), app.privateKeyFile (null; set by
# features/security/sops where the host's file has `vbump-app-key`), app.every ("30m").
#
# Rollback: `features.nix.equilibrium.enable = lib.mkForce false;` on the host. Its open
# issues and pull requests stay on GitHub; /var/cache/equilibrium can be removed.
#
# Health probe (on the host, no root needed):
#   systemctl is-active equilibrium equilibrium-token \
#     && journalctl -u equilibrium -n 50 --no-pager \
#     && systemctl show equilibrium-token -p ActiveEnterTimestamp
#   (as root: test -s /run/equilibrium-token/token)
{
  config,
  inputs,
  lib,
  pkgs,
  settings,
  ...
}: let
  inherit (lib) mkOption types;
  cfg = config.features.nix.equilibrium;
  vci = pkgs.callPackage ../../../rust/tools/vci/default.nix {};
  # The accounts are Voltaic's (#457, rust/tools/nixos-users): the minter's.
  voltaic = import ../../nixos/users/voltaic.nix;
  minted = cfg.app.privateKeyFile != null;

  tokenDir = "/run/equilibrium-token";
  tokenFile = "${tokenDir}/token";
  cacheDir = "/var/cache/equilibrium";

  # equilibrium's own durations: <n>h, <n>m, <n>s, each at most once, largest first.
  duration = types.strMatching "([0-9]+h)?([0-9]+m)?([0-9]+s)?";

  toml = pkgs.formats.toml {};
  repoOf = r:
    {inherit (r) github;}
    // lib.optionalAttrs (r.ignore != []) {inherit (r) ignore;}
    // lib.optionalAttrs (r.manifests != []) {inherit (r) manifests;}
    // lib.optionalAttrs (r.split != []) {inherit (r) split;}
    // lib.optionalAttrs (!r.release) {inherit (r) release;}
    // lib.optionalAttrs r.publish {inherit (r) publish;};
  # The agent's own Claude Code configuration, instead of the operator's interactive one
  # (equilibrium's README, "The agent"). With the operator's settings every session got
  # read-only permissions `-p` cannot answer, plus hooks written for interactive use in
  # particular repositories, and produced no diff. The command below loads no user,
  # project or local settings (no hooks, plugins or permission rules from them) and no MCP
  # servers; `dontAsk` denies whatever this file does not allow. It may edit files and run
  # the build and test toolchain; it may not commit, push, or write through gh. Defence in
  # depth only: equilibrium gives it no token, a throwaway work tree, and pushes itself
  # after its diff guard. The managed (policy) settings and their credential guard still
  # apply.
  agentSettings = pkgs.writeText "equilibrium-agent-settings.json" (builtins.toJSON {
    permissions = {
      allow = ["Read" "Edit" "Write" "Glob" "Grep" "Bash" "WebFetch" "WebSearch" "TodoWrite" "Task"];
      deny = [
        "Bash(git push:*)"
        "Bash(git commit:*)"
        "Bash(git remote:*)"
        "Bash(git config:*)"
        "Bash(gh pr:*)"
        "Bash(gh issue:*)"
        "Bash(gh release:*)"
        "Bash(gh repo:*)"
        "Bash(gh auth:*)"
        "Bash(gh workflow:*)"
        "Bash(gh secret:*)"
        "Bash(cargo publish:*)"
        "Bash(npm publish:*)"
        "Bash(uv publish:*)"
      ];
    };
  });
  # The brief by file: with every failing check's log it can pass Linux's 128 KiB limit on
  # one argument. The file sits beside the work tree, never in it.
  agentCommand = [
    "claude"
    "-p"
    "--setting-sources"
    ""
    "--settings"
    "${agentSettings}"
    "--strict-mcp-config"
    "--permission-mode"
    "dontAsk"
    "--no-session-persistence"
    "Your task is in the file {brief_file}. Read it first and follow it."
  ];

  configValue =
    {
      inherit (cfg) interval;
      cache = cacheDir;
      github.token_file = tokenFile;
      agent = {
        inherit (cfg.agent) command concurrency timeout;
        max_attempts = cfg.agent.maxAttempts;
        max_files = cfg.agent.maxFiles;
        max_lines = cfg.agent.maxLines;
      };
      repo = map repoOf cfg.repos;
    }
    // lib.optionalAttrs (limitsValue != {}) {limits = limitsValue;};
  # [limits]: only the keys set, so equilibrium's own defaults (observe 8, jobs 4, git 4,
  # max_wait 15m) hold for the rest.
  limitsValue = lib.filterAttrs (_: v: v != null) {
    inherit (cfg.limits) observe jobs git;
    max_wait = cfg.limits.maxWait;
  };
  # MemoryHigh one unit under MemoryMax: the kernel reclaims and throttles there before the
  # OOM killer acts at the cap.
  memoryParts = builtins.match "([0-9]+)([KMGT])" cfg.memoryMax;
  memoryHigh = "${toString (lib.toInt (builtins.head memoryParts) - 1)}${builtins.elemAt memoryParts 1}";
  configFile = toml.generate "equilibrium.toml" configValue;

  minter = [
    "${vci}/bin/vci-token"
    "--app-id"
    cfg.app.appId
    "--key-file"
    "%d/app-key"
    "--out"
    tokenFile
    "--repo-slug"
    cfg.app.installationRepo
    "--every"
    cfg.app.every
    "--wide"
    "--curl"
    "${pkgs.curl}/bin/curl"
    "--openssl"
    (lib.getExe' pkgs.openssl "openssl")
  ];

  # The first mint may still be in flight when equilibrium starts.
  awaitToken = pkgs.writeShellScript "equilibrium-await-token" ''
    for _ in $(seq 1 60); do
      [ -s ${tokenFile} ] && exit 0
      sleep 2
    done
    echo "equilibrium: no token in ${tokenFile} yet (see equilibrium-token.service)" >&2
    exit 1
  '';

  repoType = types.submodule {
    options = {
      github = mkOption {
        type = types.strMatching "[^/]+/[^/]+";
        description = "OWNER/NAME on GitHub.";
      };
      ignore = mkOption {
        type = types.listOf types.str;
        default = [];
        description = "Dependencies (as its manifests name them) left where they are.";
      };
      release = mkOption {
        type = types.bool;
        default = true;
        description = "Release it after equilibrium's own merged work (equilibrium's default; written to the TOML only when false).";
      };
      publish = mkOption {
        type = types.bool;
        default = false;
        description = "Must stay false: repositories publish from their own tag workflows, equilibrium only tags (Industrial/equilibrium#13; equilibrium refuses `publish = true`).";
      };
      manifests = mkOption {
        type = types.listOf types.str;
        default = [];
        description = "Manifests to read besides the ones found by convention.";
      };
      split = mkOption {
        type = types.listOf (types.strMatching "[^*]+/[*]");
        default = [];
        example = ["rust/tools/*"];
        description = ''
          `dir/*` patterns whose child directories are lanes: each its own branch
          (equilibrium/lane/<dir>), pull request and agent attempts, waiting only on its
          own dependencies (equilibrium's README, "Lanes"). Written only when set.
        '';
      };
    };
  };
in {
  options.features.nix.equilibrium = {
    configValue = mkOption {
      type = types.attrs;
      readOnly = true;
      internal = true;
      default = configValue;
      description = "What the generated equilibrium.toml holds (read by the assay suite).";
    };
    package = mkOption {
      type = types.package;
      inherit (inputs.equilibrium.packages.${pkgs.stdenv.hostPlatform.system}) default;
      defaultText = lib.literalExpression "inputs.equilibrium.packages.\${system}.default";
      description = "The equilibrium package (its binary `equilibrium`).";
    };
    user = mkOption {
      type = types.str;
      default = settings.username;
      defaultText = lib.literalExpression "settings.username";
      description = "Who equilibrium runs as: the operator, whose Claude Code login the agent uses.";
    };
    home = mkOption {
      type = types.str;
      default = config.users.users.${cfg.user}.home or "/home/${cfg.user}";
      defaultText = lib.literalExpression "config.users.users.\${user}.home";
      description = "HOME for the unit: the operator's (Claude Code's login, gh's and cargo's state).";
    };
    interval = mkOption {
      type = duration;
      default = "30m";
      description = "Between passes of `equilibrium watch`.";
    };
    repos = mkOption {
      type = types.listOf repoType;
      default = [];
      description = "The repositories kept on each other's latest releases (`[[repo]]`).";
    };
    memoryMax = mkOption {
      type = types.strMatching "([2-9]|[1-9][0-9]+)[KMGT]";
      default = "8G";
      description = ''
        The unit's memory cap (systemd MemoryMax), over equilibrium, its agent sessions and
        their builds together; MemoryHigh is one unit below it, and no swap past it. The
        host's budget is one build agent at a time under 8G.
      '';
    };
    limits = {
      observe = mkOption {
        type = types.nullOr (types.ints.between 1 256);
        default = null;
        description = "Repositories observed at once (`[limits] observe`); null keeps equilibrium's default (8).";
      };
      jobs = mkOption {
        type = types.nullOr (types.ints.between 1 256);
        default = null;
        description = "Dependees acted on at once (`[limits] jobs`); null keeps equilibrium's default (4).";
      };
      git = mkOption {
        type = types.nullOr (types.ints.between 1 256);
        default = null;
        description = "git processes at once (`[limits] git`); null keeps equilibrium's default (4).";
      };
      maxWait = mkOption {
        type = types.nullOr duration;
        default = null;
        description = "The longest one rate-limit wait before a pass gives up (`[limits] max_wait`); null keeps equilibrium's default (15m).";
      };
    };
    agent = {
      command = mkOption {
        type = types.listOf types.str;
        default = agentCommand;
        defaultText = lib.literalExpression ''["claude" "-p" "--setting-sources" "" "--settings" <its own settings> "--strict-mcp-config" "--permission-mode" "dontAsk" "--no-session-persistence" "… {brief_file} …"]'';
        description = "The LLM CLI run on a red pull request; {brief} is the brief, {brief_file} a file holding it.";
      };
      # Sized for a port to a new major version (Voltaic 0.3 → 3 of equilibrium itself:
      # 37 .vlt files, ~12.5k lines). A session cut off by `timeout` keeps its work and the
      # next attempt continues from it (equilibrium's executor), so attempts add up:
      # 4 × 90 min = 6 h of agent time per update, then `equilibrium:needs-human`. Fewer,
      # longer sessions spend less on re-reading the repository, the guide and the logs.
      maxAttempts = mkOption {
        type = types.ints.between 1 10;
        default = 4;
        description = "Agent attempts per red pull request.";
      };
      maxFiles = mkOption {
        type = types.ints.between 1 100000;
        default = 200;
        description = "The most files one agent session may change (equilibrium's diff guard).";
      };
      maxLines = mkOption {
        type = types.ints.between 1 10000000;
        default = 40000;
        description = "The most lines (added + removed) one agent session may change: a rewrite counts each line twice.";
      };
      concurrency = mkOption {
        type = types.ints.between 1 64;
        # Each session runs builds; the host's budget is one build agent at a time.
        default = 1;
        description = "Agent sessions at once, across all repositories: at most this many fixes start per pass, oldest pull request first; the rest wait their turn (equilibrium notes them as queued).";
      };
      timeout = mkOption {
        type = duration;
        default = "90m";
        description = "The longest one agent session runs.";
      };
    };
    app = {
      appId = mkOption {
        type = types.strMatching "[0-9]+|Iv[0-9A-Za-z.]+";
        default = "5886494";
        description = "The GitHub App's numeric App ID (or its Client ID): vbump-nixos-dotfiles.";
      };
      installationRepo = mkOption {
        type = types.strMatching "[^/]+/[^/]+";
        default = "Industrial/equilibrium";
        description = "A repository the app is installed on: how its installation is found. The token is not narrowed to it.";
      };
      privateKeyFile = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "/run/secrets/vbump-app-key";
        description = ''
          A root-only file holding a private key of the GitHub App `appId`. null (no key on
          the host): neither unit is defined. features/security/sops sets it to the
          decrypted `vbump-app-key` where the host's secrets file has one. It reaches only
          equilibrium-token, through LoadCredential.
        '';
      };
      every = mkOption {
        type = types.strMatching "[0-9]+[smhd]?";
        default = "30m";
        description = "How often a new token is minted (GitHub's installation tokens last an hour).";
      };
    };
  };

  config = lib.mkMerge [
    {
      warnings = lib.optional (!minted) ''
        features.nix.equilibrium is on but has no GitHub App key, so its units are not
        defined: add `vbump-app-key` to secrets/hosts/${config.networking.hostName}.json
        (docs/runbooks/equilibrium.md, step 2), or set
        features.nix.equilibrium.app.privateKeyFile.'';
    }

    (lib.mkIf minted {
      assertions = [
        {
          assertion = cfg.repos != [];
          message = "features.nix.equilibrium: list at least one repository in `repos`.";
        }
        {
          assertion = lib.all (r: !r.publish) cfg.repos;
          message = "features.nix.equilibrium: `publish = true` is gone: each repository publishes from its own tag workflow; equilibrium only opens the release pull request and tags (Industrial/equilibrium#13).";
        }
        {
          assertion = lib.any (a: lib.hasInfix "{brief}" a || lib.hasInfix "{brief_file}" a) cfg.agent.command;
          message = "features.nix.equilibrium: agent.command must pass the brief ({brief} or {brief_file}).";
        }
      ];

      # The minter's account (Voltaic's fragment): primary group `equilibrium`, which the
      # token file is readable by and the equilibrium unit joins.
      users = voltaic.fragments.equilibrium-token;

      environment.systemPackages = [cfg.package];

      systemd.services.equilibrium-token = {
        description = "equilibrium-token: the vbump GitHub App's installation-wide token for equilibrium";
        wantedBy = ["multi-user.target"];
        wants = ["network-online.target"];
        after = ["network-online.target"];
        serviceConfig = {
          Type = "simple";
          ExecStart = lib.escapeShellArgs minter;
          Restart = "always";
          RestartSec = "30s";
          User = "equilibrium-token";
          Group = "equilibrium";
          # The key: root-only on disk, copied by systemd into this unit's credentials
          # directory, readable by this unit's user alone (never the operator).
          LoadCredential = ["app-key:${cfg.app.privateKeyFile}"];
          RuntimeDirectory = "equilibrium-token";
          RuntimeDirectoryMode = "0750";
          # A restart keeps the last token, so equilibrium's calls keep working across it.
          RuntimeDirectoryPreserve = "yes";
          # The token file: 0440, equilibrium-token:equilibrium.
          UMask = "0227";
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
          PrivateDevices = true;
          ProtectProc = "invisible";
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectControlGroups = true;
          NoNewPrivileges = true;
          RestrictSUIDSGID = true;
          LockPersonality = true;
          CapabilityBoundingSet = "";
        };
      };

      systemd.services.equilibrium = {
        description = "equilibrium: Industrial's repositories kept on each other's latest releases";
        wantedBy = ["multi-user.target"];
        wants = ["network-online.target" "equilibrium-token.service"];
        after = ["network-online.target" "nix-daemon.socket" "equilibrium-token.service"];
        # The operator's shell PATH, in its order (systemd's `path` adds /bin to each), then
        # the tools themselves as a fallback; systemd's defaults (coreutils, ...) come last.
        path =
          [
            "/run/wrappers"
            "${cfg.home}/.nix-profile"
            "/etc/profiles/per-user/${cfg.user}"
            "/nix/var/nix/profiles/default"
            "/run/current-system/sw"
          ]
          ++ [config.nix.package pkgs.gh pkgs.git pkgs.curl pkgs.cargo pkgs.rustc];
        environment = {
          HOME = cfg.home;
          USER = cfg.user;
          NIX_REMOTE = "daemon";
          NO_COLOR = "1";
        };
        serviceConfig = {
          Type = "simple";
          ExecStartPre = awaitToken;
          ExecStart = lib.escapeShellArgs ["${cfg.package}/bin/equilibrium" "watch" "--config" "${configFile}"];
          # SIGTERM ends a pass cleanly with 130.
          SuccessExitStatus = "130";
          Restart = "on-failure";
          RestartSec = "2min";
          User = cfg.user;
          # The token file's group; the operator's own shell is not a member.
          SupplementaryGroups = ["equilibrium"];
          CacheDirectory = "equilibrium";
          CacheDirectoryMode = "0750";
          WorkingDirectory = cacheDir;
          # A desktop shares the host: agent sessions and builds yield to it.
          Nice = 10;
          IOSchedulingClass = "idle";
          # The cap covers the agent sessions and their builds (one cgroup): a runaway
          # pass is OOM-killed inside it, never the desktop; Restart brings it back.
          MemoryMax = cfg.memoryMax;
          MemoryHigh = memoryHigh;
          MemorySwapMax = "0";
          # The operator's home stays writable (Claude Code, gh, cargo keep state there).
          ProtectSystem = "full";
          PrivateTmp = true;
          PrivateDevices = true;
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectControlGroups = true;
          NoNewPrivileges = true;
          RestrictSUIDSGID = true;
          LockPersonality = true;
        };
      };
    })
  ];
}
