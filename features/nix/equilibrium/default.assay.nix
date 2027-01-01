# Colocated suite for features/nix/equilibrium/default.nix: the token minter and the
# reconciler, as whom they run and with what argv, the generated TOML, and that nothing
# runs (only a warning) while the GitHub App's key is absent.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  operator = nixos.defaultSettings.username;

  # A stand-in for the flake input's package: its path is all a unit needs.
  stub = {
    type = "derivation";
    name = "equilibrium-stub";
    outPath = "/nix/store/00000000000000000000000000000000-equilibrium-stub";
  };
  vpilotStub = {
    type = "derivation";
    name = "id_vpilot-stub";
    outPath = "/nix/store/11111111111111111111111111111111-id_vpilot-stub";
  };
  stubInputs = {
    equilibrium.packages.x86_64-linux.default = stub;
    id_vpilot.packages.x86_64-linux.default = vpilotStub;
  };
  # The operator's pinned uid (features/nixos/users): the vpilot daemon's socket is under it.
  operatorUid = {
    users.users.${operator} = {
      isNormalUser = true;
      uid = 1000;
    };
  };

  repos = [
    {github = "Industrial/id_effect";}
    {
      github = "Industrial/equilibrium";
      ignore = ["voltaic-driver" "voltaic-diag"];
    }
    {
      github = "Industrial/nixos-dotfiles";
      split = ["rust/tools/*"];
    }
  ];
  keyed = nixos.eval {
    inputs = stubInputs;
    modules = [
      ./default.nix
      operatorUid
      {
        features.nix.equilibrium = {
          inherit repos;
          app.privateKeyFile = "/run/secrets/vbump-app-key";
        };
      }
    ];
  };
  # The rollback runner, discovery by topic with no [[repo]], and the train's guide.
  rolledBack = nixos.eval {
    inputs = stubInputs;
    modules = [
      ./default.nix
      operatorUid
      {
        features.nix.equilibrium = {
          inherit repos;
          app.privateKeyFile = "/k";
          agent.runner = "claude";
        };
      }
    ];
  };
  discovering = nixos.eval {
    inputs = stubInputs;
    modules = [
      ./default.nix
      operatorUid
      {
        features.nix.equilibrium = {
          app.privateKeyFile = "/k";
          discover = {
            topic = "id-effect-train";
            ignore = ["id_effect" "id_effect_cli"];
          };
          agent.guide = "Adopt id_effect::from_result.";
        };
      }
    ];
  };
  noUid = nixos.eval {
    inputs = stubInputs;
    modules = [
      ./default.nix
      {
        features.nix.equilibrium = {
          inherit repos;
          app.privateKeyFile = "/k";
        };
      }
    ];
  };
  keyless = nixos.eval {
    inputs = stubInputs;
    modules = [./default.nix {features.nix.equilibrium = {inherit repos;};}];
  };
  noRepos = nixos.eval {
    inputs = stubInputs;
    modules = [./default.nix operatorUid {features.nix.equilibrium.app.privateKeyFile = "/k";}];
  };
  publishing = nixos.eval {
    inputs = stubInputs;
    modules = [
      ./default.nix
      {
        features.nix.equilibrium = {
          repos = [
            {
              github = "o/a";
              publish = true;
            }
          ];
          app.privateKeyFile = "/k";
        };
      }
    ];
  };
  limited = nixos.eval {
    inputs = stubInputs;
    modules = [
      ./default.nix
      {
        features.nix.equilibrium = {
          inherit repos;
          app.privateKeyFile = "/k";
          memoryMax = "12G";
          limits = {
            observe = 16;
            maxWait = "5m";
          };
        };
      }
    ];
  };
  failed = c: map (a: a.message) (builtins.filter (a: !a.assertion) c.assertions);

  minter = keyed.systemd.services.equilibrium-token;
  minterExec = minter.serviceConfig.ExecStart;
  svc = keyed.systemd.services.equilibrium;
  exec = svc.serviceConfig.ExecStart;
  # The generated TOML's value (pkgs.formats.toml writes it at build; read back here
  # without building anything).
  toml = keyed.features.nix.equilibrium.configValue;
  pathOf = svc.environment.PATH;
in
  assay.suite "nix-equilibrium" {
    # The key is absent: neither unit, no minter account, and a warning naming the runbook.
    noUnitsWithoutKey = assay.eq [(keyless.systemd.services ? equilibrium) (keyless.systemd.services ? equilibrium-token) (keyless.users.users ? equilibrium-token)] [false false false];
    warnsWithoutKey = assay.eq (lib.any (w: lib.hasInfix "docs/runbooks/equilibrium.md" w && lib.hasInfix "vbump-app-key" w) keyless.warnings) true;
    noWarningWithKey = assay.eq (lib.any (w: lib.hasInfix "features.nix.equilibrium" w) keyed.warnings) false;
    evaluatesClean = assay.eq (failed keyed) [];
    refusesNoRepos = assay.eq (lib.any (m: lib.hasInfix "at least one repository" m) (failed noRepos)) true;
    # The vpilot runner's socket comes from the operator's uid: none, no socket, refused.
    refusesVpilotWithoutUid = assay.eq (lib.any (m: lib.hasInfix "needs the operator's uid" m) (failed noUid)) true;
    # Repositories publish from their own tag workflows; equilibrium only tags (#13).
    refusesPublish = assay.eq (lib.any (m: lib.hasInfix "`publish = true` is gone" m) (failed publishing)) true;

    # The minter: its own account (group equilibrium), the key only as its credential,
    # the vbump app, the installation found through equilibrium's repository, and --wide.
    minterUser = assay.eq [minter.serviceConfig.User minter.serviceConfig.Group keyed.users.users.equilibrium-token.group keyed.users.users.equilibrium-token.isSystemUser] ["equilibrium-token" "equilibrium" "equilibrium" true];
    keyAsMinterCredential = assay.eq minter.serviceConfig.LoadCredential ["app-key:/run/secrets/vbump-app-key"];
    keyPathOnlyByCredentialDir = assay.eq [(lib.hasInfix "--key-file %d/app-key" minterExec) (lib.hasInfix "vbump-app-key" minterExec)] [true false];
    minterArgv = assay.eq (map (s: lib.hasInfix s minterExec) ["/bin/vci-token " "--app-id 5886494" "--repo-slug Industrial/equilibrium" "--every 30m" "--out /run/equilibrium-token/token" "--wide"]) [true true true true true true];
    minterToolsAbsolute = assay.eq (map (f: lib.hasInfix "${f} /nix/store/" minterExec) ["--curl" "--openssl"]) [true true];
    tokenFileForTheGroup = assay.eq [minter.serviceConfig.UMask minter.serviceConfig.RuntimeDirectory minter.serviceConfig.RuntimeDirectoryMode minter.serviceConfig.RuntimeDirectoryPreserve] ["0227" "equilibrium-token" "0750" "yes"];
    minterSandboxed = assay.eq [minter.serviceConfig.ProtectSystem minter.serviceConfig.ProtectHome minter.serviceConfig.NoNewPrivileges minter.serviceConfig.CapabilityBoundingSet] ["strict" true true ""];

    # equilibrium: the operator, with the token's group, never the key.
    runsAsTheOperator = assay.eq [svc.serviceConfig.User svc.serviceConfig.SupplementaryGroups svc.environment.HOME] [operator ["equilibrium"] "/home/${operator}"];
    neverSeesTheKey = assay.eq [(svc.serviceConfig ? LoadCredential) (lib.hasInfix "vbump-app" exec)] [false false];
    watchArgv = assay.eq [(lib.hasPrefix "${stub.outPath}/bin/equilibrium watch --config /nix/store/" exec) (lib.hasSuffix "-equilibrium.toml" exec)] [true true];
    afterTheMinter = assay.eq (map (u: builtins.elem "equilibrium-token.service" svc.${u}) ["wants" "after"]) [true true];
    restartsAndStopsCleanly = assay.eq [svc.serviceConfig.Restart svc.serviceConfig.SuccessExitStatus svc.serviceConfig.CacheDirectory] ["on-failure" "130" "equilibrium"];
    # The unit's cgroup caps the agent sessions and their builds: the OOM killer ends a
    # runaway pass, not the desktop. No swap headroom past the cap.
    memoryCapped = assay.eq [svc.serviceConfig.MemoryMax svc.serviceConfig.MemoryHigh svc.serviceConfig.MemorySwapMax] ["8G" "7G" "0"];
    memoryCapOption = assay.eq [limited.systemd.services.equilibrium.serviceConfig.MemoryMax limited.systemd.services.equilibrium.serviceConfig.MemoryHigh] ["12G" "11G"];
    # [limits]: absent unless set, then exactly what was set.
    noLimitsByDefault = assay.eq (toml ? limits) false;
    limitsInToml = assay.eq limited.features.nix.equilibrium.configValue.limits {
      observe = 16;
      max_wait = "5m";
    };
    # The operator's PATH order: setuid wrappers, the user's profiles, the system's.
    operatorPath = assay.eq (map (p: lib.hasInfix p pathOf) ["/run/wrappers/bin" "/home/${operator}/.nix-profile/bin" "/etc/profiles/per-user/${operator}/bin" "/run/current-system/sw/bin"]) [true true true true];
    fallbackTools = assay.eq (map (n: lib.hasInfix "-${n}-" pathOf) ["gh" "git" "curl" "cargo"]) [true true true true];

    # The TOML equilibrium reads.
    tokenFileInToml = assay.eq toml.github {token_file = "/run/equilibrium-token/token";};
    cacheAndInterval = assay.eq [toml.cache toml.interval] ["/var/cache/equilibrium" "30m"];
    agentInToml = assay.eq (removeAttrs toml.agent ["command"]) {
      max_attempts = 4;
      # One agent session at a time: each runs builds, and the host's budget is one build
      # agent at once (2026-12-28, a 17.8 GB spike).
      concurrency = 1;
      timeout = "90m";
      max_files = 200;
      max_lines = 40000;
    };
    # The agent runs with a configuration of its own: no user/project/local settings (the
    # operator's hooks and read-only permissions), no MCP servers, dontAsk over its own
    # settings file, and the brief by file. By default through `vpilot run`: a session of
    # the operator's daemon (its socket under the operator's uid), capped in its own scope
    # at memoryMax and nice 10 (the daemon's service is not), without the daemon's ssh agent
    # or GitHub tokens, stopped 5 minutes before equilibrium's own timeout (90m).
    agentThroughVpilot = let
      c = toml.agent.command;
      after = flag: builtins.elemAt c (lib.lists.findFirstIndex (a: a == flag) null c + 1);
      rest = lib.drop (lib.lists.findFirstIndex (a: a == "--") null c + 1) c;
      unset = builtins.filter (v: v != null) (lib.imap0 (i: a:
        if i > 0 && builtins.elemAt c (i - 1) == "--unset-env"
        then a
        else null)
      c);
    in
      assay.eq {
        exe = builtins.head c;
        socket = after "--socket";
        verb = builtins.elemAt c 3;
        dir = builtins.elemAt c 4;
        timeout = after "--timeout";
        memory = after "--memory-max";
        nice = after "--nice";
        noSshAgentOrTokens = lib.all (v: builtins.elem v unset) ["SSH_AUTH_SOCK" "GH_TOKEN" "GITHUB_TOKEN"];
        brief = lib.hasInfix "{brief_file}" (after "--brief");
        settingSources = builtins.elemAt rest 1;
        ownSettings = lib.hasPrefix "/nix/store/" (builtins.elemAt rest 3);
        mode = lib.last rest;
        strictMcp = builtins.elem "--strict-mcp-config" rest;
        noPrint = !(builtins.elem "-p" c) && !(builtins.elem "--no-session-persistence" c);
      } {
        exe = "${vpilotStub.outPath}/bin/vpilot";
        socket = "/run/user/1000/vpilot/api.sock";
        verb = "run";
        dir = ".";
        timeout = "5100";
        memory = "8G";
        nice = "10";
        noSshAgentOrTokens = true;
        brief = true;
        settingSources = "";
        ownSettings = true;
        mode = "dontAsk";
        strictMcp = true;
        noPrint = true;
      };
    # The rollback: `claude -p` in this unit, as before.
    agentRollback = let
      c = rolledBack.features.nix.equilibrium.configValue.agent.command;
      after = flag: builtins.elemAt c (lib.lists.findFirstIndex (a: a == flag) null c + 1);
    in
      assay.eq [
        (builtins.head c)
        (builtins.elemAt c 1)
        (after "--setting-sources")
        (lib.hasPrefix "/nix/store/" (after "--settings"))
        (after "--permission-mode")
        (builtins.elem "--strict-mcp-config" c)
        (builtins.elem "--no-session-persistence" c)
        (lib.hasInfix "{brief_file}" (lib.last c))
        (lib.any (lib.hasInfix "{brief}") c)
      ] ["claude" "-p" "" true "dontAsk" true true true false];
    noGuideByDefault = assay.eq (toml.agent ? guide) false;
    noDiscoverByDefault = assay.eq (toml ? discover) false;
    # [[discover]]: the topic in the org, the installation's repositories only, the hold.
    discoverInToml = assay.eq discovering.features.nix.equilibrium.configValue.discover [
      {
        topic = "id-effect-train";
        owner = "Industrial";
        installed = true;
        ignore = ["id_effect" "id_effect_cli"];
      }
    ];
    discoveryAloneIsEnough = assay.eq [(failed discovering) (discovering.features.nix.equilibrium.configValue ? repo)] [[] false];
    guideInToml = assay.eq discovering.features.nix.equilibrium.configValue.agent.guide "Adopt id_effect::from_result.";
    reposInToml = assay.eq toml.repo [
      {github = "Industrial/id_effect";}
      {
        github = "Industrial/equilibrium";
        ignore = ["voltaic-driver" "voltaic-diag"];
      }
      {
        github = "Industrial/nixos-dotfiles";
        split = ["rust/tools/*"];
      }
    ];
  }
