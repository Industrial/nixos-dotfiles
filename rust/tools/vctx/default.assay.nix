# Colocated suite for rust/tools/vctx/default.nix — the buildRustPackage derivation
# of the agents' read/search MCP server (GH-355).
#
# Built with callPackage from the pinned nixpkgs. Claims read the derivation's
# attributes; Cargo.toml is TOML and is parsed, so the Nix identity is checked
# against the crate's own, and the dependency list and source are checked for what
# vctx must not have: a way to run commands or open connections.
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;

  pkg = pkgs.callPackage ./default.nix {};
  manifest = builtins.fromTOML (builtins.readFile ./Cargo.toml);
  crate = manifest.package;
  sources = builtins.attrNames (builtins.readDir ./src);
  vlt = builtins.filter (lib.hasSuffix ".vlt") sources;
  text = lib.concatMapStrings (f: builtins.readFile (./src + "/${f}")) vlt;
in
  assay.suite "vctx" {
    pnameIsTheCrateName = assay.eq pkg.pname crate.name;
    versionIsTheCrateVersion = assay.eq pkg.version crate.version;
    usesBuildRustPackage = assay.eq (pkg ? cargoDeps && pkg ? cargoBuildType) true;
    vendorsFromCargoLock = assay.eq (pkg.cargoHash or null) null;
    standaloneWorkspace = assay.eq (manifest.workspace or null) {};
    idEffectPinned = assay.eq manifest.dependencies.id_effect "=0.13.0";
    voltaicPinned = assay.eq [manifest.build-dependencies.voltaic-driver manifest.build-dependencies.voltaic-diag] ["=0.3.0" "=0.3.0"];

    # The direct dependencies are the runtime, the policy's globs, the walk, the pattern and
    # the wire: nothing that spawns processes or speaks HTTP.
    directDependencies = assay.eq (builtins.attrNames manifest.dependencies) ["globset" "id_effect" "ignore" "regex" "serde_json"];
    # No shell execution and no network: the source never reaches for a process or a socket.
    noProcessOrSocketInSource =
      assay.eq (map (s: lib.hasInfix s text) ["process::Command" "std::net" "TcpStream" "UdpSocket" "TcpListener"]) [false false false false false];
    allSourceIsVoltaic = assay.eq (builtins.sort builtins.lessThan sources) (builtins.sort builtins.lessThan (vlt ++ ["lib.rs" "main.rs"]));

    mainProgram = assay.eq pkg.meta.mainProgram "vctx";
    linuxOnly =
      assay.eq [(builtins.all (lib.hasSuffix "-linux") pkg.meta.platforms) (builtins.elem "x86_64-linux" pkg.meta.platforms)] [true true];
  }
