{
  description = "Industrial NixOS dotfiles — unified fleet flake";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";

    # Every input follows this nixpkgs unless it is listed in `separateNixpkgs` (in
    # `outputs` below) with a reason. `checks.<system>.flake-lock-follows` enforces it
    # against flake.lock, so a new input that drags in its own nixpkgs fails CI.

    # Shared library-only inputs, hoisted so the lock holds one copy of each instead of
    # one per consumer. None of them carries packages: they are systems lists, flake
    # helpers and the flake-compat shim, so a single pin cannot change what gets built.
    systems.url = "github:nix-systems/default";

    flake-utils = {
      url = "github:numtide/flake-utils";
      inputs.systems.follows = "systems";
    };

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };

    flake-compat = {
      url = "github:NixOS/flake-compat";
      flake = false;
    };

    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Follows nixpkgs, against the Hyprland wiki's default advice, on purpose. The wiki
    # (content/nix/cachix.md) warns that overriding nixpkgs makes the Hyprland Cachix
    # useless. This fleet does not use that cache: hyprland.cachix.org is in neither
    # nixConfig nor nix.settings (features/nixos/default.nix), so Hyprland already builds
    # from source and the warning costs nothing here. What a second nixpkgs does cost is
    # the mesa mismatch the wiki documents (installing-hyprland-on-nixos.md, Hyprland
    # issue #5148): Hyprland linked against one mesa, the system's GL driver from another.
    # One nixpkgs removes that class of bug. Hyprland's own needs (lua5_5 for the Lua
    # config) were checked against the root pin on 2026-11-20: lua5_5 5.5.1, mesa 26.3.0.
    # Revisit only if the fleet adopts the Hyprland Cachix; then drop this follows.
    hyprland = {
      url = "github:hyprwm/hyprland";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.pre-commit-hooks.inputs.flake-compat.follows = "flake-compat";
    };

    quickshell = {
      url = "github:quickshell-mirror/quickshell/28771c7c74b42e20afca0b1b63980cb46515537c";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    caelestia-shell = {
      url = "github:caelestia-dots/shell";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.quickshell.follows = "quickshell";
    };

    nixvim = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
      inputs.systems.follows = "systems";
    };

    nix-vscode-extensions = {
      url = "github:nix-community/nix-vscode-extensions";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    stylix = {
      url = "github:danth/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
      inputs.systems.follows = "systems";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # oomkiller's package, NixOS module and checks (#875). Pinned to a release tag: equilibrium
    # moves refs it finds in a URL, and leaves unpinned inputs alone.
    id_voomkiller = {
      url = "github:Industrial/id_voomkiller/v0.1.4";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # vrun, command output without the noise (#946): a package only. Pinned to a release
    # tag, as above.
    id_vrun = {
      url = "github:Industrial/id_vrun/v0.4.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # vagent, one microVM per agent session (ADR-0009): a package only; the slots stay in
    # features/ai/agent-vm. Pinned to a release tag, as above.
    id_vagent = {
      url = "github:Industrial/id_vagent/v0.2.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vgateway = {
      url = "github:Industrial/id_vgateway/v0.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vpilot = {
      url = "github:Industrial/id_vpilot/v0.10.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # vatlas, the operator's graph browser (features/ai/vatlas). Tag-pinned; equilibrium moves it.
    id_vatlas = {
      url = "github:Industrial/id_vatlas/v0.11.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # The rust/tools crates moved to their own repositories (#1032). Tag-pinned; equilibrium moves them.
    id_vtailnet = {
      url = "github:Industrial/id_vtailnet/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vhealth = {
      url = "github:Industrial/id_vhealth/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vposture = {
      url = "github:Industrial/id_vposture/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vwatch = {
      url = "github:Industrial/id_vwatch/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # vdiff, the closure differ (#1032; features/cli/vdiff, the update notifier). Tag-pinned.
    id_vdiff = {
      url = "github:Industrial/id_vdiff/v0.1.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vctx = {
      url = "github:Industrial/id_vctx/v0.2.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vaudit = {
      url = "github:Industrial/id_vaudit/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vnotify = {
      url = "github:Industrial/id_vnotify/v0.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vlocate = {
      url = "github:Industrial/id_vlocate/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vexporter = {
      url = "github:Industrial/id_vexporter/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vmon = {
      url = "github:Industrial/id_vmon/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vverify = {
      url = "github:Industrial/id_vverify/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vfim = {
      url = "github:Industrial/id_vfim/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vpush = {
      url = "github:Industrial/id_vpush/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vwhy = {
      url = "github:Industrial/id_vwhy/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vbump = {
      url = "github:Industrial/id_vbump/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # A GitHub Release only, not on crates.io (its security-key library is a git
    # dependency). Its filter lists (uAssets, EasyList) are pinned by its own flake.lock,
    # which its nix/package.nix reads; the lock bumps happen in that repository.
    id_vwebbrowser = {
      url = "github:Industrial/id_vwebbrowser/v0.5.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vgc = {
      url = "github:Industrial/id_vgc/v0.1.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vopt = {
      url = "github:Industrial/id_vopt/v0.1.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vgen = {
      url = "github:Industrial/id_vgen/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vfiles = {
      url = "github:Industrial/id_vfiles/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vfetch = {
      url = "github:Industrial/id_vfetch/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vcache = {
      url = "github:Industrial/id_vcache/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vdaemon-proxy = {
      url = "github:Industrial/id_vdaemon-proxy/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vbuild = {
      url = "github:Industrial/id_vbuild/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vdeploy = {
      url = "github:Industrial/id_vdeploy/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vswitch = {
      url = "github:Industrial/id_vswitch/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vci = {
      url = "github:Industrial/id_vci/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # The id_v agent toolbelt (#1072): features/ai/<tool>, packages only. Tag-pinned;
    # equilibrium moves them.
    id_vcheck = {
      url = "github:Industrial/id_vcheck/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vdap = {
      url = "github:Industrial/id_vdap/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vdocs = {
      url = "github:Industrial/id_vdocs/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vedit = {
      url = "github:Industrial/id_vedit/v0.1.4";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vledger = {
      url = "github:Industrial/id_vledger/v0.2.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vmem = {
      url = "github:Industrial/id_vmem/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vscript = {
      url = "github:Industrial/id_vscript/v0.1.3";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vtest = {
      url = "github:Industrial/id_vtest/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vvcs = {
      url = "github:Industrial/id_vvcs/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    id_vweb = {
      url = "github:Industrial/id_vweb/v0.1.3";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Deliberately does NOT follow nixpkgs, for now. Built against the root pin, the
    # locked assay (fd6b48ca) fails to link: `ld: cannot find -lsqlite3`. Its
    # buildRustPackage declares only pkg-config, and rusqlite's libsqlite3-sys (not
    # `bundled`) emits `-lsqlite3` with no sqlite in buildInputs. Under its own pin
    # (rustc 1.97.1) the binary links without it (no libsqlite3 in NEEDED); under the
    # root pin (rustc 1.99.1) the linker demands it. Tried 2026-11-20 (drv
    # h46igm72...-assay-0.3.0). The fix belongs upstream (Industrial/assay#11):
    # `buildInputs = [pkgs.sqlite]` in Industrial/assay's mkCrate. Once that lands, add
    # `inputs.nixpkgs.follows = "nixpkgs"` and drop assay from `separateNixpkgs` below.
    assay.url = "github:Industrial/assay";

    emerald = {
      url = "github:Industrial/emerald";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    voltaic = {
      url = "github:Industrial/voltaic";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # The dependency-equilibrium reconciler over Industrial's repositories
    # (features/nix/equilibrium): `packages.<system>.default`, its one binary wrapped with
    # gh, git and curl as a PATH fallback. Its only input is nixpkgs, which follows ours.
    # Pinned to a release tag: equilibrium moves this pin itself after each of its own
    # releases (release PR, tag; Industrial/equilibrium#13), and vdeploy deploys the merge.
    equilibrium = {
      url = "github:Industrial/equilibrium/v0.3.2";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    deploy-rs = {
      url = "github:serokell/deploy-rs";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.utils.follows = "flake-utils";
      inputs.flake-compat.follows = "flake-compat";
    };

    claude-desktop = {
      url = "github:poeck/claude-desktop-nix-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Secure Boot for NixOS: lzbt, a Rust bootloader installer that reads bootspec and
    # signs what it puts on the ESP. It replaces the Python systemd-boot installer only on
    # a host with features.hardening.secureBoot.enable (features/nixos/boot, ADR-0007);
    # everywhere else the module is imported but inert. nixpkgs dropped lanzaboote-tool, so
    # this is the only source. Pinned to a release tag. Every input it brings follows ours:
    # crane has no inputs, rust-overlay and the git-hooks source (unused by its outputs)
    # take our nixpkgs and flake-compat. Exception to the Voltaic + id_effect rule granted
    # for GH-184: adopting upstream, not writing a new installer.
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.pre-commit.inputs.flake-compat.follows = "flake-compat";
    };

    # microVMs for agent sessions (ADR-0009, #353): its guest module and generated
    # cloud-hypervisor runner are used as they are (features/ai/agent-vm); its host module is
    # not (features/virtualisation/microvm-host runs each VM under its own user). Adopted
    # upstream, not rewritten. Its only other input, spectrum, is source for its own
    # spectrum-os examples and builds nothing the fleet uses.
    microvm = {
      url = "github:microvm-nix/microvm.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Secrets (#340): sops-nix decrypts the files under secrets/ at activation with each
    # host's ed25519 ssh host key (features/security/sops). Adopted upstream, used as it
    # is. Its only input is nixpkgs, which follows ours.
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Pull-based convergence; not packaged in nixpkgs. See ADR-0002.
    comin = {
      url = "github:nlewo/comin";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.treefmt-nix.follows = "treefmt-nix";
      inputs.flake-compat.follows = "flake-compat";
    };

    # numtide's package set for coding agents — the source of openhands-agent-canvas
    # (features/ai/openhands). OpenHands is absent from nixpkgs entirely: verified
    # 2026-11-04 against this repo's pin, nixos-unstable and master, with no packaging PR
    # open, so there is nothing to wait for here.
    #
    # Deliberately does NOT follow nixpkgs, unlike most inputs above. It pins its own
    # nixpkgs (885ba4d0) and the package is a buildNpmPackage whose npm-deps hash and
    # wrapper are fixed against that pin plus a specific uv and python3. Overriding nixpkgs
    # would invalidate the FOD hash and discard the interpreter pin that keeps uvx from
    # fetching an unsupported CPython at runtime. One extra nixpkgs in the lock is the
    # cheaper trade.
    #
    # Builds from source here. The flake declares numtide's binary cache in nixConfig, but
    # Nix ignores substituters from a non-root flake, so it is not in effect — adding it to
    # the fleet's nix settings would be a separate trust decision, not a side effect of
    # installing a package.
    #
    # Its library-only inputs (systems, flake-parts, treefmt-nix) do follow the root:
    # they shape the flake's outputs, not the derivations, so the packages keep building
    # from numtide's nixpkgs. Verified by an unchanged openhands-agent-canvas drvPath.
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      inputs.systems.follows = "systems";
      inputs.flake-parts.follows = "flake-parts";
      inputs.treefmt-nix.follows = "treefmt-nix";
    };

    # Prebuilt nix-index databases, so `comma` can answer "which package ships this
    # binary?" immediately instead of each host spending a multi-hour local `nix-index`
    # run to build the same index.
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Source-only: the upstream Nushell script collection. Consumed in wave 6 to emit a
    # selected set of completers at build time; nothing from it is vendored into this repo.
    #
    # Pinned to a rev, not tracking the default branch: the input bump in 5dae8688 brought
    # upstream's rewritten git completer (64 KB -> 106 KB), which alone added ~8 ms to the
    # replayed interactive startup and put bin/ci/shell-budget over its 4.0x budget on
    # every run since (35.3 ms vs 27.6 ms on drakkar, same harness, only that file
    # swapped). Moving this pin is a startup-budget decision: re-run bin/ci/shell-budget
    # with the new rev before bumping it, and drop "git" from cli.shellInit.completers if
    # the rewrite is wanted.
    nu-scripts = {
      url = "github:nushell/nu_scripts/19c49e09e1970a11db235fd38477dd5fa44e56bc";
      flake = false;
    };
  };

  nixConfig = {
    extra-substituters = ["https://nix-community.cachix.org"];
    # The one nix-community signing key, as published at https://nix-community.org/cache/
    # and by the Cachix API (app.cachix.org/api/v1/cache/nix-community), checked
    # 2026-11-20. Same key as nix.settings in features/nixos/default.nix.
    extra-trusted-public-keys = [
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    ];
  };

  outputs = inputs @ {self, ...}: let
    inherit (inputs.nixpkgs) lib;
    system = "x86_64-linux";
    pkgs = inputs.nixpkgs.legacyPackages.${system};
    hosts = (import ./common/fleet.nix).names;
    mkHost = import ./lib/mk-host.nix {inherit inputs;};
    nixosConfigurations =
      lib.genAttrs hosts mkHost
      // {
        # Installer ISO configuration
        installer = lib.nixosSystem {
          inherit system;
          modules = [./installer/configuration.nix];
        };
      };
    deployLib = inputs.deploy-rs.lib.${system};

    # Root inputs allowed to bring their own nixpkgs, each with the reason. Everything else
    # must resolve every nixpkgs-shaped node it reaches in flake.lock to the root's.
    separateNixpkgs = {
      llm-agents = "FOD hashes and the uv/python pin are fixed against its own nixpkgs";
      assay = "fails to link against the root pin (-lsqlite3); fix pending in Industrial/assay#11";
    };

    # Walks flake.lock and fails when an input reaches a nixpkgs (github nixpkgs,
    # nixpkgs.lib, or a channel nixexprs tarball) other than the root's, unless the root
    # input it hangs off is in `separateNixpkgs`. Also fails on a stale allowlist entry.
    flakeLockFollows = let
      lock = builtins.fromJSON (builtins.readFile ./flake.lock);
      inherit (lock) nodes;
      rootInputs = nodes.${lock.root}.inputs;
      # A lock input is a node name, or a follows path walked from the root.
      resolve = spec:
        if builtins.isString spec
        then spec
        else lib.foldl' (node: name: resolve nodes.${node}.inputs.${name}) lock.root spec;
      rootNixpkgs = resolve rootInputs.nixpkgs;
      isNixpkgs = node: let
        l = node.locked or {};
      in
        builtins.elem (lib.toLower (l.repo or "")) ["nixpkgs" "nixpkgs.lib"]
        || lib.hasSuffix "nixexprs.tar.xz" (l.url or "");
      # Every node reachable from root input `k`, once each (the graph has cycles, e.g.
      # caelestia-shell <-> caelestia-cli), with the first input path that reached it.
      reachable = k:
        builtins.genericClosure {
          startSet = [
            {
              key = resolve rootInputs.${k};
              path = [k];
            }
          ];
          operator = item:
            lib.mapAttrsToList (name: spec: {
              key = resolve spec;
              path = item.path ++ [name];
            }) (nodes.${item.key}.inputs or {});
        };
      offendersOf = k:
        map (item: "${lib.concatStringsSep "/" item.path} -> ${item.key}")
        (lib.filter (item: item.key != rootNixpkgs && isNixpkgs nodes.${item.key}) (reachable k));
      offenders = lib.concatMap offendersOf (lib.filter (k: !(separateNixpkgs ? ${k})) (builtins.attrNames rootInputs));
      stale = lib.filter (k: !(rootInputs ? ${k}) || offendersOf k == []) (builtins.attrNames separateNixpkgs);
      report =
        lib.optionalString (offenders != []) ''
          These inputs reach a nixpkgs other than the root's. Add
          `inputs.<name>.follows = "nixpkgs"` in flake.nix, or list the root input in
          `separateNixpkgs` with a reason:
          ${lib.concatMapStrings (o: "  ${o}\n") offenders}''
        + lib.optionalString (stale != []) ''
          These `separateNixpkgs` entries no longer pin a separate nixpkgs (or are not
          inputs at all); remove them:
          ${lib.concatMapStrings (s: "  ${s}\n") stale}'';
    in
      pkgs.runCommand "flake-lock-follows" {inherit report;} (
        if report == ""
        then "touch $out"
        else ''
          printf '%s' "$report" >&2
          exit 1
        ''
      );
    mkDeployNode = hostname: {
      inherit hostname;
      profiles.system = {
        # Profile owner must be root for NixOS system activation.
        # SSH as tom; escalate via passwordless sudo (operator-ssh.nix).
        user = "root";
        sshUser = "tom";
        interactiveSudo = false;
        # Disable rollback features to avoid dbus subscription timeout during switch.
        # The dbus monitor can fail if systemd/journald are restarting mid-switch.
        magicRollback = false;
        autoRollback = false;
        # No --no-check-sigs (#342): the closure is accepted because every fleet host signs
        # its builds with a key in the target's trusted-public-keys, not because the operator
        # is a trusted user. Untrusted, the daemon would ignore the flag anyway; this makes the
        # legacy rollback fail the same way whether or not the operator is still trusted.
        checkSigs = true;
        path = deployLib.activate.nixos nixosConfigurations.${hostname};
      };
    };
  in {
    inherit nixosConfigurations;

    # Build with: nix build .#installer-iso
    packages.${system} = {
      installer-iso = nixosConfigurations.installer.config.system.build.isoImage;
      # The compartments guest kernel (#425): nix build .#compartment-guest-kernel
      compartment-guest-kernel = pkgs.callPackage ./features/compartments/guest-kernel/package.nix {};
      # The posture scorecard and its gate (#347): bin/ci/posture runs it.
      vposture = inputs.id_vposture.packages.${system}.default;
    };

    deploy = {
      type = "deploy";
      nodes = lib.genAttrs hosts mkDeployNode;
    };

    # Anduril NixOS STIG VM tests — one derivation per verified control, named
    # `stig-V-<id>`. Seven controls cannot be verified by evaluating configuration at all
    # (see security.stig.deferredVerification); these are what prove them.
    # Run all: moon run stig-vm-test     One: nix build .#checks.<system>.stig-V-268140
    stigVmTests = import ./features/security/stig/tests/vm {inherit pkgs lib;};

    # Per-host compliance report — the artifact an assessor asks for. This benchmark ships no
    # OVAL/SCAP content (all 103 checks are manual), so nothing off the shelf can produce it.
    #   nix build .#stigReport.muninn && cat result/report.md
    stigReport = lib.genAttrs hosts (hostname:
      import ./features/security/stig/lib/report.nix {
        inherit pkgs lib;
        inherit (nixosConfigurations.${hostname}) config;
      });

    # Per-host declared posture facts for vposture (#347, #351): lib/posture.nix.
    #   nix eval --json .#postureFacts.muninn | vposture declared --facts /dev/stdin --json
    postureFacts = lib.genAttrs hosts (hostname: let
      host = nixosConfigurations.${hostname};
    in
      (import ./lib/posture.nix {inherit lib;}).facts {
        inherit (host) config;
        hostName = hostname;
        operator = host._module.specialArgs.settings.username;
        stigSummary = self.stigReport.${hostname}.passthru.summary;
        lock = builtins.fromJSON (builtins.readFile ./flake.lock);
      });

    # deploy-rs's checks, once per node (`deploy-schema-<host>`, `deploy-activate-<host>`)
    # rather than once over all of them. The combined pair evaluates every host in one
    # attribute, which needs more than 11 GB of evaluator memory and so cannot be evaluated
    # on a 16 GB CI runner at all (bin/ci/flake-checks); per node, each is one host's worth.
    # Same checks, same schema: each node is validated inside the full `deploy` attrset
    # with only its own entry under `nodes`.
    checks.${system} =
      lib.foldl' (acc: host:
        acc
        // lib.mapAttrs' (name: lib.nameValuePair "${name}-${host}")
        (deployLib.deployChecks (self.deploy // {nodes = {${host} = self.deploy.nodes.${host};};})))
      {}
      hosts
      // (builtins.removeAttrs self.stigVmTests ["passthru"])
      # The STIG test host's own configuration (muninn, ADR-0008): the operator logs on, three
      # wrong passwords lock the account at the console and through GDM's PAM service, and the
      # operator gets back in over SSH with a key and releases it (GH-349).
      // {stig-test-host-logon = import ./features/security/stig/tests/test-host-logon.nix {inherit pkgs inputs;};}
      # features/nix/vverify's VM test: a corrupted store path is reported.
      // {vverify-vm = import ./features/nix/vverify/test.nix {inherit pkgs;};}
      # features/security/vfim (#375): STIG V-268153 on vfim under base-safe, switched in and
      # out; a tampered /etc file raises the metric and the alert reaches ntfy through the
      # fleet's Prometheus and Alertmanager; the AIDE rollback runs.
      // {vfim-vm = import ./features/security/vfim/test.nix {inherit pkgs;};}
      # features/security/vaudit (#403): under base-safe, switched in and out; a user's audit
      # events counted per rule key, the privilege probed, a kernel backlog message reaching
      # ntfy through the fleet's Prometheus and Alertmanager.
      // {vaudit-vm = import ./features/security/vaudit/test.nix {inherit pkgs;};}
      # features/cli/oomkiller (#871): id_voomkiller's module under base-safe, switched in and
      # out; tom's hog killed past 90% only while it is in.
      // {oomkiller-vm = import ./features/cli/oomkiller/test.nix {inherit pkgs inputs;};}
      # features/nixos/users' VM test (GH-187): accounts, locked root, operator SSH, sudo and
      # console login across a switch and a rollback, under perl, userborn, and perl -> userborn.
      // lib.listToAttrs (map (mode: lib.nameValuePair "users-vm-${mode}" (import ./features/nixos/users/test.nix {inherit pkgs mode;})) ["perl" "userborn" "migrate"])
      # vbuild's two-node test and fan-out benchmark (features/fleet/vbuild-vm-test.nix: it
      # runs the fleet's feature, so it stays here while the package is Industrial/id_vbuild's).
      // {vbuild-vm = import ./features/fleet/vbuild-vm-test.nix {inherit pkgs;};}
      # The same against a builder that does not trust the connecting user (#342).
      // {
        vbuild-vm-untrusted = import ./features/fleet/vbuild-vm-test.nix {
          inherit pkgs;
          untrusted = true;
        };
      }
      # vwebbrowser's rendering test: JS, CSS, a web font and video over HTTPS, a
      # target=_blank child tab, exit 0 on close. The three tests are id_vwebbrowser's
      # (nix/*-test.nix at the pinned tag), run here with the fleet's pkgs, the package
      # the feature installs.
      // {vwebbrowser-vm = import "${inputs.id_vwebbrowser}/nix/vm-test.nix" {inherit pkgs;};}
      # vwebbrowser's egress proof: a full session behind a client firewall that
      # lets only the fixture server through refuses nothing (egress-vm-test.nix).
      // {vwebbrowser-egress-vm = import "${inputs.id_vwebbrowser}/nix/egress-vm-test.nix" {inherit pkgs;};}
      # vwebbrowser's WebAuthn test (#819): QEMU's emulated security keys (a FIDO2 key with
      # a PIN, a U2F-only key) against a relying party that verifies on its side
      # (webauthn-vm-test.nix). It builds QEMU with those keys, so it is a check of its own.
      // {vwebbrowser-webauthn-vm = import "${inputs.id_vwebbrowser}/nix/webauthn-vm-test.nix" {inherit pkgs;};}
      # vwebbrowser's take-over of the default browser on drakkar, switched into and out of
      # live, probed as the user (features/network/vwebbrowser/test-live-switch.nix, #492).
      // {vwebbrowser-live-switch = import ./features/network/vwebbrowser/test-live-switch.nix {inherit pkgs inputs;};}
      # features/nixos/boot's Secure Boot path (GH-184): systemd-boot -> lanzaboote -> reboot
      # -> rollback to systemd-boot -> reboot, through OVMF and the ESP. lanzaboote-vm deploys
      # comin's way on muninn's profile layout; lanzaboote-vdeploy-vm runs the real vdeploy
      # apply on drakkar's, including the boot step failing for missing keys.
      // {lanzaboote-vm = import ./features/nixos/boot/test.nix {inherit pkgs inputs;};}
      // {lanzaboote-vdeploy-vm = import ./features/nixos/boot/test-vdeploy.nix {inherit pkgs inputs;};}
      # ... and muninn's gate once it is on vdeploy (#437): createKeys, keys before lzbt.
      // {lanzaboote-vdeploy-vm-muninn = import ./features/nixos/boot/test-vdeploy-muninn.nix {inherit pkgs inputs;};}
      # features/nix/vdaemon-proxy in a VM (#157).
      // {vdaemon-proxy-vm = import ./features/nix/vdaemon-proxy/test.nix {inherit pkgs;};}
      # ... and switched into and out of a running system.
      // {vdaemon-proxy-live-switch-vm = import ./features/nix/vdaemon-proxy/test-live-switch.nix {inherit pkgs;};}
      # ... in conformance mode, with builds and GCs racing the queries (#183).
      // {vdaemon-proxy-conformance-vm = import ./features/nix/vdaemon-proxy/test-conformance.nix {inherit pkgs;};}
      # ... answering read-only ops natively, with the kill switch (#183).
      // {vdaemon-proxy-native-vm = import ./features/nix/vdaemon-proxy/test-native.nix {inherit pkgs;};}
      # features/nix/vpush's VM test: builds pushed to vcache, substituted by a fresh store.
      // {vpush-vm = import ./features/nix/vpush/test.nix {inherit pkgs;};}
      # The same against a cache that trusts only root: vpush in Signed mode (#342).
      // {
        vpush-vm-untrusted = import ./features/nix/vpush/test.nix {
          inherit pkgs;
          untrusted = true;
        };
      }
      # features/network/ssh (#350): post-quantum-only kex and no RSA host key, switched into
      # and out of live on a plain and a STIG base-safe node, probed as the operator and
      # through the vpush and remote-build ssh paths.
      // {ssh-pq-vm = import ./features/network/ssh/test.nix {inherit pkgs;};}
      # features/nix/vfetch's VM test: a substitution goes through vfetch serve.
      // {vfetch-vm = import ./features/nix/vfetch/test.nix {inherit pkgs;};}
      # features/nix/vcache's request counters (GH-248): counted, flushed, served by node_exporter.
      // {vcache-metrics-vm = import ./features/nix/vcache/test-metrics.nix {inherit pkgs;};}
      # features/nixos/vfiles's VM test: add, remove, adopt, fall back, report drift.
      // {vfiles-vm = import ./features/nixos/vfiles/test.nix {inherit pkgs;};}
      # features/nix/vdeploy's VM test (#159): commits faster than a build, still converges.
      // {vdeploy-vm = import ./features/nix/vdeploy/test.nix {inherit pkgs;};}
      # features/nixos/vgen's VM test: prunes keep the booted, current and pinned
      # generations, the boot menu follows, and pins survive vgc.
      // {vgen-vm = import ./features/nixos/vgen/test.nix {inherit pkgs;};}
      # features/nix/vhealth's VM test: a service active per systemd with its port closed is down.
      // {vhealth-vm = import ./features/nix/vhealth/test.nix {inherit pkgs;};}
      # vdeploy deploy mode (#160): a forced-failing health check rolls back; and the take-over's
      # end state (GH-225: comin's tombstone dropped), switched in and out live by vdeploy.
      // {vdeploy-rollback-vm = import ./features/nix/vdeploy/test-rollback.nix {inherit pkgs;};}
      // {vdeploy-takeover-vm = import ./features/nix/vdeploy/test-takeover.nix {inherit pkgs;};}
      # ... and the wake (GH-246): switched in and out live under STIG base-safe, woken by
      # the operator over ssh, refused to others, never killed, recovering a deleted FIFO.
      // {vdeploy-wake-vm = import ./features/nix/vdeploy/test-wake.nix {inherit pkgs;};}
      # ... and a crash in the health window boots the previous generation, through EFI and
      # systemd-boot (GH-225).
      // {vdeploy-crash-vm = import ./features/nix/vdeploy/test-crash.nix {inherit pkgs;};}
      # ... and the eval cache (GH-243): a commit vci built is planned with its signed record
      # and no local evaluation; tampered and unsigned records fall back; switched in and out
      # live under STIG base-safe.
      // {vdeploy-evalcache-vm = import ./features/nix/vdeploy/test-evalcache.nix {inherit pkgs;};}
      # ... and build provenance (#376): vci's signed record verified before a switch, warn
      # deploys anyway, enforce refuses tampered and missing records and keeps the
      # generation; switched into enforce and back out live under STIG base-safe.
      // {vdeploy-attest-vm = import ./features/nix/vdeploy/test-attest.nix {inherit pkgs;};}
      # ... and `fleet rollback` (#256): the operator rolls a STIG base-safe host back over ssh
      # with vswitch while vdeploy is dead, and vdeploy then waits for a newer commit.
      // {vdeploy-fleet-rollback-vm = import ./features/nix/vdeploy/test-fleet-rollback.nix {inherit pkgs;};}
      # GH-185: drakkar's /etc under setup-etc.pl vs system.etc.overlay (measurement).
      // lib.listToAttrs (map (variant: lib.nameValuePair "etc-overlay-${variant}" (import ./features/nixos/etc-overlay/test.nix {inherit pkgs inputs variant;})) ["stock" "on"])
      # features/nixos/etc-overlay: switched into and out of, live and cold, state kept.
      // {etc-overlay-live-switch = import ./features/nixos/etc-overlay/test-live-switch.nix {inherit pkgs inputs;};}
      # ... and the same gate on every other fleet host, each with its own config and state.
      // lib.listToAttrs (map (hostname: lib.nameValuePair "etc-overlay-live-switch-${hostname}" (import ./features/nixos/etc-overlay/test-live-switch.nix {inherit pkgs inputs hostname;})) (lib.remove "drakkar" hosts))
      # features/cli/vswitch (GH-241): a local switch as a non-root user, health-checked,
      # rolled back when unhealthy, refused when marked bad; test and boot.
      // {vswitch-vm = import ./features/cli/vswitch/test.nix {inherit pkgs;};}
      # features/monitoring/vexporter (GH-248): the store, gcroots and generations read under
      # STIG base-safe; a failed source never blanks the file.
      // {vexporter-vm = import ./features/monitoring/vexporter/test.nix {inherit pkgs;};}
      # features/monitoring/vposture (#347, #351): switched in and out under STIG base-safe, probed as
      # a normal user and as the vposture user; an unlisted socket raises the gauge.
      // {vposture-vm = import ./features/monitoring/vposture/test.nix {inherit pkgs;};}
      # features/security/tailscale-guest: a userspace tailscaled for a guest tailnet beside
      # the home one, against headscale; inbound closed by the kernel and by shields-up
      # (with a control that shows the forwarding), switched in and out live.
      // {tailscale-guest-vm = import ./features/security/tailscale-guest/test.nix {inherit pkgs;};}
      # features/nix/vci (GH-242): main and open PRs built on the cache host, substituted by
      # a client with zero local builds; switched in and out live.
      // {vci-vm = import ./features/nix/vci/test.nix {inherit pkgs;};}
      # features/security/vwatch (#348): every upstream against a local stub, under STIG
      # base-safe; findings, sources down, issues upserted by marker; switched in and out live.
      // {vwatch-vm = import ./features/security/vwatch/test.nix {inherit pkgs;};}
      # features/cli/vlocate (GH-245): the fleet's systems and the command-not-found hint in
      # nushell, fish and zsh, as a normal user.
      // {vlocate-vm = import ./features/cli/vlocate/test.nix {inherit pkgs;};}
      # features/ai/agent-vm (ADR-0009, #353): a microVM nested in a STIG test-host VM, probed
      # from inside the guest, the feature switched in and out live.
      // {agent-vm = import ./features/ai/agent-vm/test.nix {inherit pkgs inputs;};}
      # sops (#340): each host's ageRecipient in common/fleet.nix is ssh-to-age of its hostKey,
      # the identity sops-nix decrypts with on that host.
      // {
        sops-recipients = let
          fleet = import ./common/fleet.nix;
          pairs = lib.concatMapStrings (n: "${n} ${fleet.hosts.${n}.hostKey} ${fleet.hosts.${n}.ageRecipient}\n") fleet.sopsHosts;
        in
          pkgs.runCommand "sops-recipients" {nativeBuildInputs = [pkgs.ssh-to-age];} ''
            while read -r host type key want; do
              got=$(printf "%s %s" "$type" "$key" | ssh-to-age)
              if [ "$got" != "$want" ]; then
                echo "$host: ageRecipient $want, but ssh-to-age of hostKey gives $got" >&2
                exit 1
              fi
              echo "$host: ok"
            done <<'EOF'
            ${pairs}EOF
            touch $out
          '';
        # features/ai/vpilot: every mesh host's meshId (common/fleet.nix) is the SHA-256 of
        # its committed certificate's DER, the fingerprint `vpilot mesh-id` prints and the
        # other hosts pin. A certificate for "cluster", as vpilot's own.
        vpilot-mesh-ids = let
          fleet = import ./common/fleet.nix;
          pairs = lib.concatMapStrings (n: "${n} ${./features/ai/vpilot/mesh + "/${n}.crt"} ${fleet.hosts.${n}.meshId}\n") fleet.meshHosts;
        in
          pkgs.runCommand "vpilot-mesh-ids" {nativeBuildInputs = [pkgs.openssl];} ''
            while read -r host crt want; do
              got=$(openssl x509 -in "$crt" -outform der | sha256sum | cut -d' ' -f1)
              if [ "$got" != "$want" ]; then
                echo "$host: meshId $want, but its certificate's fingerprint is $got" >&2
                exit 1
              fi
              openssl x509 -in "$crt" -noout -ext subjectAltName | grep -q 'DNS:cluster' || {
                echo "$host: the certificate is not for \"cluster\", the mesh's server name" >&2
                exit 1
              }
              echo "$host: ok"
            done <<'EOF'
            ${pairs}EOF
            touch $out
          '';
      }
      # features/security/sops (#340): the canary decrypted on muninn's configuration (perl
      # activation) and drakkar's (userborn, the unit before sysinit), both on the /etc
      # overlay; a fresh-install first boot, a cold boot, a live switch out and back in.
      // lib.listToAttrs (map (mode: lib.nameValuePair "sops-vm-${mode}" (import ./features/security/sops/test.nix {inherit pkgs inputs mode;})) ["perl" "userborn"])
      # The operator's password from sops (#341), on muninn's configuration (perl) and
      # drakkar's (userborn): an enrolled fresh install, a live switch out and back in on an
      # installed host, and a host key that no longer decrypts.
      // lib.listToAttrs (map (mode: lib.nameValuePair "operator-password-vm-${mode}" (import ./features/security/sops/test-operator-password.nix {inherit pkgs inputs mode;})) ["perl" "userborn"])
      # Store signing and an untrusted operator (#342), on muninn's configuration (perl) and
      # drakkar's (userborn): signed/unsigned/stranger copies, a live switch into and out of
      # operatorTrusted = false, the service users, and a key that does not arrive.
      // lib.listToAttrs (map (mode: lib.nameValuePair "store-signing-vm-${mode}" (import ./features/nixos/users/test-signing.nix {inherit pkgs inputs mode;})) ["perl" "userborn"])
      // {flake-lock-follows = flakeLockFollows;};

    formatter.${system} = pkgs.alejandra;
  };
}
