# Colocated suite for rust/tools/vleak/default.nix — the buildRustPackage derivation
# of the vleak store credential scanner (#367).
#
# Built with callPackage from the pinned nixpkgs. Claims read the derivation's
# attributes; Cargo.toml is TOML and is parsed, so the Nix identity is checked
# against the crate's own.
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;

  pkg = pkgs.callPackage ./default.nix {};
  manifest = builtins.fromTOML (builtins.readFile ./Cargo.toml);
  crate = manifest.package;
  overlay = builtins.fromTOML (builtins.readFile ./rules/vleak.toml);
  gitleaksRules = builtins.fromTOML (builtins.readFile "${pkgs.gitleaks.src}/config/gitleaks.toml");
  ids = rules: map (r: r.id) rules;
in
  assay.suite "vleak" {
    pnameIsTheCrateName = assay.eq pkg.pname crate.name;
    versionIsTheCrateVersion = assay.eq pkg.version crate.version;

    usesBuildRustPackage = assay.eq (pkg ? cargoDeps && pkg ? cargoBuildType) true;
    vendorsFromCargoLock = assay.eq (pkg.cargoHash or null) null;
    standaloneWorkspace = assay.eq (manifest.workspace or null) {};

    idEffectPinned = assay.eq [manifest.dependencies.id_effect manifest.dependencies.id_effect_cli] ["=0.13.0" "=0.13.0"];
    voltaicPinned = assay.eq [manifest.build-dependencies.voltaic-driver manifest.build-dependencies.voltaic-diag] ["=0.3.0" "=0.3.0"];
    nixStoreCoreByPath = assay.eq manifest.dependencies.nix-store-core {path = "../nix-store-core";};
    vendoredSqlite = assay.eq (pkg.dontCargoUseSystemLibs or false) true;

    pathDependencyInSource =
      assay.eq (map (f: builtins.pathExists "${pkg.src}/${f}") ["vleak/Cargo.lock" "vleak/src/app.vlt" "vleak/rules/vleak.toml" "vleak/testdata/scan.toml" "nix-store-core/src/db.vlt"]) [true true true true true];
    buildsTheVleakCrate = assay.eq [pkg.cargoRoot pkg.buildAndTestSubdir] ["vleak" "vleak"];

    # The rules are gitleaks' own, as data: the configuration ships in gitleaks'
    # source, and it holds the rule kinds the store must be scanned for.
    gitleaksRulesAreData = assay.eq (builtins.all (id: builtins.elem id (ids gitleaksRules.rules)) ["private-key" "age-secret-key" "github-pat" "github-fine-grained-pat" "anthropic-api-key" "aws-access-token"]) true;

    # vleak's overlay: the store-specific rules (a working tree's .git, .env, the Claude
    # login, gh's token, ssh and age key files, sops plaintext, Tailscale keys), and
    # generic-api-key off.
    overlayRules =
      assay.eq (ids overlay.rules) ["sourcegraph-access-token" "tailscale-key" "git-directory" "env-file" "claude-credentials" "gh-hosts-token" "ssh-private-key-file" "age-key-file" "sops-plaintext"];
    overlayDisables = assay.eq overlay.disabled ["generic-api-key"];
    # The one gitleaks rule the overlay replaces (narrowed: a bare 40-hex string is a git id).
    overlayReplaces = assay.eq (builtins.filter (id: builtins.elem id (ids gitleaksRules.rules)) (ids overlay.rules)) ["sourcegraph-access-token"];

    mainProgram = assay.eq pkg.meta.mainProgram "vleak";
    linuxOnly =
      assay.eq [(builtins.all (lib.hasSuffix "-linux") pkg.meta.platforms) (builtins.elem "x86_64-linux" pkg.meta.platforms)] [true true];
  }
