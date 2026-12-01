# Colocated suite for rust/tools/vwatch/default.nix — the buildRustPackage derivation
# of the upstream security-baseline watcher (#348).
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
  fixtures = ["stig-old.xccdf.xml" "stig-new.xccdf.xml" "stig.expected.md" "openssh-old.html" "openssh-new.html" "openssh.expected.md" "release-old.json" "release-new.json" "release.expected.md" "tags-old.json" "tags-new.json" "tag.expected.md" "commits-old.json" "commits-new.json" "activity.expected.md"];
in
  assay.suite "vwatch" {
    pnameIsTheCrateName = assay.eq pkg.pname crate.name;
    versionIsTheCrateVersion = assay.eq pkg.version crate.version;
    usesBuildRustPackage = assay.eq (pkg ? cargoDeps && pkg ? cargoBuildType) true;
    vendorsFromCargoLock = assay.eq (pkg.cargoHash or null) null;
    standaloneWorkspace = assay.eq (manifest.workspace or null) {};
    idEffectPinned = assay.eq [manifest.dependencies.id_effect manifest.dependencies.id_effect_cli] ["=0.13.0" "=0.13.0"];
    voltaicPinned = assay.eq [manifest.build-dependencies.voltaic-driver manifest.build-dependencies.voltaic-diag] ["=0.3.0" "=0.3.0"];
    # Every watcher's recorded old and new upstream answer, and the issue body they give,
    # is in the source the checkPhase tests run against.
    fixturesInSource = assay.eq (builtins.all (f: builtins.pathExists "${pkg.src}/tests/fixtures/${f}") fixtures) true;
    mainProgram = assay.eq pkg.meta.mainProgram "vwatch";
    linuxOnly =
      assay.eq [(builtins.all (lib.hasSuffix "-linux") pkg.meta.platforms) (builtins.elem "x86_64-linux" pkg.meta.platforms)] [true true];
  }
