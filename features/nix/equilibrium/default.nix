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
#   equilibrium-token  id_vci's vci-token with `--wide`: reads the vbump GitHub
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
#                      (`user`, default settings.username), so the LLM agent (`agent.command`;
#                      default `vpilot run`, a session of the operator's vpilot daemon capped in
#                      its own scope, see vpilotCommand; rollback `agent.runner = "claude"`,
#                      `claude -p`; both with a configuration of their own, see agentSettings) runs with the operator's Claude Code
#                      login. HOME is the operator's, PATH reaches the operator's profiles
#                      (claude, gh, git, curl, nix, cargo), with gh, git, curl, nix and
#                      cargo appended as a fallback. The TOML's `[github] token_file` is the
#                      minted token (re-read at every gh/git call); the unit joins group
#                      `equilibrium` to read it. Its cache of bare mirrors and work trees is
#                      /var/cache/equilibrium (CacheDirectory, owned by the operator;
#                      deleting it loses nothing). SIGTERM ends a pass cleanly with 130.
#
# Options: enable; package (the flake input's packages.<system>.default); user; interval
# ("30m"); repos (github, ignore, release, manifests, split); discover (topic, owner,
# installed, ignore: members by GitHub topic each pass); agent (runner, vpilot.package,
# vpilot.socket, guide, command, maxAttempts, concurrency (1), timeout); memoryMax ("8G",
# the unit's cgroup cap over equilibrium and, for the claude runner, its sessions; the
# vpilot runner caps each session's own scope at the same size); limits (observe, jobs,
# git, maxWait; unset keys keep equilibrium's defaults); app.appId ("5886494",
# vbump-nixos-dotfiles), app.installationRepo ("Industrial/equilibrium"),
# app.privateKeyFile (null; set by features/security/sops where the host's file has
# `vbump-app-key`), app.every ("30m").
#
# Rollback: `features.nix.equilibrium.enable = lib.mkForce false;` on the host. Its open
# issues and pull requests stay on GitHub; /var/cache/equilibrium can be removed. The agent
# alone back to `claude -p` in this unit: `features.nix.equilibrium.agent.runner = "claude";`.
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
  vci = import ../../../lib/id-v.nix pkgs "id_vci";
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
  claudeFlags = [
    "--setting-sources"
    ""
    "--settings"
    "${agentSettings}"
    "--strict-mcp-config"
    "--permission-mode"
    "dontAsk"
  ];
  briefLine = "Your task is in the file {brief_file}. Read it first and follow it.";
  # The rollback (`agent.runner = "claude"`): `claude -p` as a child of this unit, under its
  # MemoryMax, Nice and environment allowlist; nothing of the session is vpilot's.
  claudeCommand = ["claude" "-p"] ++ claudeFlags ++ ["--no-session-persistence" briefLine];

  # The default (`agent.runner = "vpilot"`): `vpilot run`, an ordinary session of the
  # operator's vpilot daemon (features/ai/vpilot), so it shows in vpilot's graph and vatlas
  # during and after. The session is the daemon's child, in the daemon's user service (no
  # cap, nice 0, the login session's environment), not this unit's: so it runs capped in a
  # systemd user scope of its own (vpilot's --memory-max / --nice: vpilot-ID.scope with
  # MemoryMax = memoryMax, no swap, nice 10), the host's budget of one build agent under
  # memoryMax, and without the daemon's variables this unit never had (the ssh agent, the
  # desktop's display; no GitHub token is in the daemon's environment either). vpilot's
  # --timeout stops the session five minutes before equilibrium's own `timeout` would kill
  # the client, so the session is always stopped cleanly and its last message kept.
  uid = config.users.users.${cfg.user}.uid or null;
  seconds = d: let
    p = builtins.match "(([0-9]+)h)?(([0-9]+)m)?(([0-9]+)s)?" d;
    n = i: let
      v = builtins.elemAt p i;
    in
      if v == null
      then 0
      else lib.toInt v;
  in
    n 1 * 3600 + n 3 * 60 + n 5;
  sessionSeconds = lib.max 60 (seconds cfg.agent.timeout - 300);
  unsetEnv = ["SSH_AUTH_SOCK" "GH_TOKEN" "GITHUB_TOKEN" "DOCKER_HOST" "DISPLAY" "WAYLAND_DISPLAY" "XAUTHORITY"];
  vpilotCommand =
    [
      "${cfg.agent.vpilot.package}/bin/vpilot"
      "--socket"
      cfg.agent.vpilot.socket
      "run"
      "."
      "--timeout"
      (toString sessionSeconds)
      "--memory-max"
      cfg.memoryMax
      "--nice"
      "10"
    ]
    ++ lib.concatMap (v: ["--unset-env" v]) unsetEnv
    ++ ["--brief" briefLine "--"]
    ++ claudeFlags;
  agentCommand =
    if cfg.agent.runner == "vpilot"
    then vpilotCommand
    else claudeCommand;

  configValue =
    {
      inherit (cfg) interval;
      cache = cacheDir;
      github.token_file = tokenFile;
      agent =
        {
          inherit (cfg.agent) command concurrency timeout;
          max_attempts = cfg.agent.maxAttempts;
          max_files = cfg.agent.maxFiles;
          max_lines = cfg.agent.maxLines;
        }
        // lib.optionalAttrs (cfg.agent.guide != null) {inherit (cfg.agent) guide;};
    }
    // lib.optionalAttrs (cfg.repos != []) {repo = map repoOf cfg.repos;}
    // lib.optionalAttrs (cfg.discover.topic != null) {discover = [discoverValue];}
    // lib.optionalAttrs (limitsValue != {}) {limits = limitsValue;};
  # [[discover]]: the repositories carrying the topic, asked every pass, beside `repos` (a
  # listed one keeps its own settings; a found one gets `ignore`).
  discoverValue =
    {
      inherit (cfg.discover) topic owner installed;
    }
    // lib.optionalAttrs (cfg.discover.ignore != []) {inherit (cfg.discover) ignore;};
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
      description = "The repositories kept on each other's latest releases (`[[repo]]`), beside the ones `discover` finds.";
    };
    discover = {
      topic = mkOption {
        type = types.nullOr (types.strMatching "[a-z0-9][a-z0-9-]*");
        default = null;
        example = "id-effect-train";
        description = ''
          A GitHub topic (`[[discover]]`): every repository of `owner` carrying it is a member
          from the next pass on, with a `[[repo]]`'s defaults, beside `repos` (a repository
          listed there keeps its own settings). Null: `repos` alone.
        '';
      };
      owner = mkOption {
        type = types.strMatching "[A-Za-z0-9_.-]+";
        default = "Industrial";
        description = "Only this owner's repositories carrying the topic.";
      };
      installed = mkOption {
        type = types.bool;
        default = true;
        description = "Only the ones the GitHub App's installation (the minted token) is installed on: the ones equilibrium can push to.";
      };
      ignore = mkOption {
        type = types.listOf types.str;
        default = [];
        description = "A found repository's `ignore` (dependencies left where they are); a listed one keeps its own.";
      };
    };
    memoryMax = mkOption {
      type = types.strMatching "([2-9]|[1-9][0-9]+)[KMGT]";
      default = "8G";
      description = ''
        The unit's memory cap (systemd MemoryMax), over equilibrium and, with the claude
        runner, its agent sessions and their builds; MemoryHigh is one unit below it, and no
        swap past it. With the vpilot runner each session and its builds get the same cap in
        their own scope (vpilot's --memory-max). The host's budget is one build agent at a
        time under 8G.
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
      runner = mkOption {
        type = types.enum ["vpilot" "claude"];
        default = "vpilot";
        description = ''
          What runs an agent session (the default `command`): "vpilot", `vpilot run` as a
          session of the operator's vpilot daemon, capped in its own scope (memoryMax, nice
          10), shown in vatlas; "claude" (the rollback), `claude -p` as a child of this unit.
        '';
      };
      vpilot = {
        package = mkOption {
          type = types.package;
          inherit (inputs.id_vpilot.packages.${pkgs.stdenv.hostPlatform.system}) default;
          defaultText = lib.literalExpression "inputs.id_vpilot.packages.\${system}.default";
          description = "The id_vpilot package whose `vpilot run` the vpilot runner calls.";
        };
        socket = mkOption {
          type = types.str;
          default = "/run/user/${toString uid}/vpilot/api.sock";
          defaultText = lib.literalExpression ''"/run/user/''${toString config.users.users.''${user}.uid}/vpilot/api.sock"'';
          description = "The operator's vpilot daemon's API socket (its user service's default).";
        };
      };
      guide = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "The operator's notes for this round of updates, in every agent brief (`[agent] guide`): what to adopt, what to avoid. Null: none.";
      };
      command = mkOption {
        type = types.listOf types.str;
        default = agentCommand;
        defaultText = lib.literalExpression ''runner "vpilot": ["<vpilot>/bin/vpilot" "--socket" <socket> "run" "." "--timeout" <timeout - 5m> "--memory-max" memoryMax "--nice" "10" "--unset-env" … "--brief" "… {brief_file} …" "--" "--setting-sources" "" "--settings" <its own settings> "--strict-mcp-config" "--permission-mode" "dontAsk"]; runner "claude": ["claude" "-p" <the same claude flags> "--no-session-persistence" "… {brief_file} …"]'';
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
          assertion = cfg.repos != [] || cfg.discover.topic != null;
          message = "features.nix.equilibrium: list at least one repository in `repos`, or set `discover.topic`.";
        }
        {
          assertion = cfg.agent.runner != "vpilot" || !(lib.hasPrefix "/run/user//" cfg.agent.vpilot.socket);
          message = "features.nix.equilibrium: agent.runner \"vpilot\" needs the operator's uid (users.users.${cfg.user}.uid) for the daemon's socket, or set agent.vpilot.socket.";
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
