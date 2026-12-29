# Colocated suite for root flake.nix — the unified fleet flake.
#
# `inputs` is plain data and is read straight off the imported flake. `outputs` is called with
# the root inputs as resolved from flake.lock (common/assay/nixos.nix's resolver — the same
# algorithm as Nix's call-flake.nix), so the claims are about the outputs the flake really
# produces. Everything is lazy: reading a deploy node's fields does not evaluate the host.
let
  assay = import ./common/assay/default.nix;
  nixos = import ./common/assay/nixos.nix;
  inherit (nixos) lib;

  flake = import ./flake.nix;
  inherit (flake) inputs;
  outputs = flake.outputs (nixos.flakeInputs // {self = outputs;});

  hosts = (import ./common/fleet.nix).names;
  lock = builtins.fromJSON (builtins.readFile ./flake.lock);
  node = outputs.deploy.nodes.drakkar;
in
  assay.suite "flake" {
    # ---- inputs ---------------------------------------------------------------------------

    tracksNixpkgsUnstable = assay.eq inputs.nixpkgs.url "github:nixos/nixpkgs/nixpkgs-unstable";
    hasDeployRs = assay.eq inputs.deploy-rs.url "github:serokell/deploy-rs";
    # The prebuilt databases features/cli/nix-index consumes.
    hasNixIndexDatabase = assay.eq inputs.nix-index-database {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Source only: features/cli/shell-init copies completers out of it at build time.
    # Pinned by rev, below upstream's git completer rewrite: `nix flake update` must not move
    # it past bin/ci/shell-budget unnoticed (see the comment in flake.nix).
    hasNuScripts = assay.eq inputs.nu-scripts {
      url = "github:nushell/nu_scripts/19c49e09e1970a11db235fd38477dd5fa44e56bc";
      flake = false;
    };
    nuScriptsLockMatchesPin = assay.eq lock.nodes.nu-scripts.locked.rev "19c49e09e1970a11db235fd38477dd5fa44e56bc";
    # vwebbrowser (#1032): a GitHub Release, tag-pinned. Its filter lists (uAssets #565,
    # EasyList #708) are pinned by id_vwebbrowser's own flake.lock, no longer root inputs.
    idVwebbrowserIsTagPinned = assay.eq [inputs.id_vwebbrowser.url inputs.id_vwebbrowser.inputs.nixpkgs.follows] ["github:Industrial/id_vwebbrowser/v0.5.1" "nixpkgs"];
    noRootFilterListInputs = assay.eq [(inputs ? vwebbrowser-uassets) (inputs ? vwebbrowser-easylist)] [false false];
    # The fleet's own Rust tools come from the checkout (callPackage with a lib.fileset
    # source), or from their own repository pinned to a release tag (#875): no path: input.
    noPathInputs = assay.eq (builtins.filter (n: builtins.isString (inputs.${n}.url or null) && lib.hasPrefix "path:" inputs.${n}.url) (builtins.attrNames inputs)) [];
    idVoomkillerIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_voomkiller/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_voomkiller.url != null) inputs.id_voomkiller.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVrunIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vrun/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vrun.url != null) inputs.id_vrun.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVagentIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vagent/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vagent.url != null) inputs.id_vagent.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVgatewayIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vgateway/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vgateway.url != null) inputs.id_vgateway.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVpilotIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vpilot/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vpilot.url != null) inputs.id_vpilot.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVatlasIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vatlas/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vatlas.url != null) inputs.id_vatlas.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVtailnetIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vtailnet/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vtailnet.url != null) inputs.id_vtailnet.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVhealthIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vhealth/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vhealth.url != null) inputs.id_vhealth.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVpostureIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vposture/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vposture.url != null) inputs.id_vposture.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVwatchIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vwatch/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vwatch.url != null) inputs.id_vwatch.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVctxIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vctx/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vctx.url != null) inputs.id_vctx.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVauditIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vaudit/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vaudit.url != null) inputs.id_vaudit.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVnotifyIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vnotify/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vnotify.url != null) inputs.id_vnotify.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVgcIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vgc/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vgc.url != null) inputs.id_vgc.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVoptIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vopt/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vopt.url != null) inputs.id_vopt.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVgenIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vgen/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vgen.url != null) inputs.id_vgen.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVfilesIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vfiles/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vfiles.url != null) inputs.id_vfiles.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVfetchIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vfetch/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vfetch.url != null) inputs.id_vfetch.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVcacheIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vcache/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vcache.url != null) inputs.id_vcache.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVdaemonProxyIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vdaemon-proxy/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vdaemon-proxy.url != null) inputs.id_vdaemon-proxy.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVbuildIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vbuild/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vbuild.url != null) inputs.id_vbuild.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVdeployIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vdeploy/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vdeploy.url != null) inputs.id_vdeploy.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVswitchIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vswitch/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vswitch.url != null) inputs.id_vswitch.inputs.nixpkgs.follows] [true "nixpkgs"];
    idVciIsTagPinned = assay.eq [(builtins.match "github:Industrial/id_vci/v[0-9]+\\.[0-9]+\\.[0-9]+" inputs.id_vci.url != null) inputs.id_vci.inputs.nixpkgs.follows] [true "nixpkgs"];
    notifierIsNotAFlakeInput = assay.eq [(inputs ? nixos-update-notifier-src) (lock.nodes ? nixos-update-notifier-src)] [false false];
    # Deliberately NOT following nixpkgs: its FOD hash and interpreter pin are fixed against
    # its own nixpkgs (see the comment in flake.nix).
    # Its lib-only inputs (systems, flake-parts, treefmt-nix) do follow the root; nixpkgs not.
    llmAgentsKeepsItsOwnNixpkgs = assay.eq ((inputs.llm-agents.inputs or {}) ? nixpkgs) false;
    # Links against the root pin fail (-lsqlite3) until Industrial/assay#11 lands.
    assayKeepsItsOwnNixpkgs = assay.eq ((inputs.assay.inputs or {}) ? nixpkgs) false;
    # Everything else that carries a nixpkgs follows the root's.
    nixpkgsFollowedWhereSafe =
      assay.eq
      (map (n: inputs.${n}.inputs.nixpkgs.follows or null) ["hyprland" "nixos-hardware" "deploy-rs" "comin" "stylix" "nixvim" "emerald"])
      ["nixpkgs" "nixpkgs" "nixpkgs" "nixpkgs" "nixpkgs" "nixpkgs" "nixpkgs"];
    # The lock holds exactly three nixpkgs: the root's, llm-agents' and assay's.
    lockHasThreeNixpkgs =
      assay.eq
      (builtins.length (lib.filter (n: lib.toLower (n.locked.repo or "") == "nixpkgs" || lib.hasSuffix "nixexprs.tar.xz" (n.locked.url or "") || (n.locked.repo or "") == "nixpkgs.lib") (builtins.attrValues lock.nodes)))
      3;
    # checks.flake-lock-follows has nothing to report on the committed lock.
    lockFollowsCheckIsClean = assay.eq outputs.checks.x86_64-linux.flake-lock-follows.report "";
    # One nix-community key, the one nix-community.org/cache publishes.
    trustsOnlyTheRealNixCommunityKey =
      assay.eq flake.nixConfig.extra-trusted-public-keys ["nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="];
    # Every input the lock resolves is one the flake declares, and vice versa.
    lockMatchesDeclaredInputs =
      assay.eq (builtins.attrNames nixos.flakeInputs) (builtins.attrNames inputs);

    # `outputs` takes self plus the rest as `inputs @ {...}`.
    outputsTakeSelfAndAllInputs = assay.eq (builtins.functionArgs flake.outputs) {self = false;};

    # ---- outputs --------------------------------------------------------------------------

    # One nixosConfiguration per fleet host, plus the installer ISO's.
    hasEveryHostConfiguration =
      assay.eq (builtins.attrNames outputs.nixosConfigurations) (lib.sort (a: b: a < b) (hosts ++ ["installer"]));
    hasDrakkar = assay.eq (outputs.nixosConfigurations ? drakkar) true;
    buildsTheInstallerIso = assay.eq (outputs.packages.x86_64-linux ? installer-iso) true;

    # Deploy nodes come from the same host list — genAttrs hosts mkDeployNode — so a host
    # cannot be deployable without a configuration, or the reverse.
    hasDeployNodes = assay.eq (builtins.attrNames outputs.deploy.nodes) (lib.sort (a: b: a < b) hosts);
    deployNodeIsNamedForItsHost =
      assay.eq (lib.mapAttrs (_: n: n.hostname) outputs.deploy.nodes) (lib.genAttrs hosts (h: h));
    # Root owns the system profile; deploy logs in as tom and escalates with passwordless sudo
    # (features/fleet/operator-ssh.nix).
    activatesAsRootOverTomsSsh =
      assay.eq [node.profiles.system.user node.profiles.system.sshUser node.profiles.system.interactiveSudo] ["root" "tom" false];
    # vdeploy's one rollback (GH-225, comin gone): `fleet deploy <host> --legacy`, deploy-rs.
    # Every host vdeploy deploys keeps a deploy-rs node with a system profile to activate.
    vdeployHostsKeepTheLegacyRollback = let
      fleet = import ./common/fleet.nix;
      vdeployHosts = builtins.filter (fleet.hasRole "vdeploy") hosts;
    in
      assay.eq (map (h: [h (outputs.deploy.nodes.${h}.profiles ? system)]) vdeployHosts) [["drakkar" true] ["mimir" true] ["muninn" true]];
    # The dbus monitor behind magic rollback can time out while systemd restarts mid-switch.
    rollbackFeaturesAreOff =
      assay.eq [node.profiles.system.magicRollback node.profiles.system.autoRollback] [false false];
    # #342: the closure must carry a fleet signature; --no-check-sigs is never passed.
    legacyRollbackChecksSignatures =
      assay.eq (map (h: outputs.deploy.nodes.${h}.profiles.system.checkSigs) hosts) (map (_: true) hosts);

    stigReportForEveryHost = assay.eq (builtins.attrNames outputs.stigReport) (lib.sort (a: b: a < b) hosts);
    # vposture's declared facts (#347): one document per host, and the tool that scores them.
    postureFactsForEveryHost = assay.eq (builtins.attrNames outputs.postureFacts) (lib.sort (a: b: a < b) hosts);
    buildsVposture = assay.eq (outputs.packages.x86_64-linux ? vposture) true;
    formatterIsAlejandra = assay.eq (lib.getName outputs.formatter.x86_64-linux) "alejandra";
  }
