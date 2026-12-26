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
  # Whether the source names `s` anywhere. builtins.split, not lib.hasInfix: hasInfix is a
  # `.*s.*` match, and std::regex recurses itself out of stack on a source this size.
  names = s: builtins.length (builtins.split (lib.escapeRegex s) text) > 1;
in
  assay.suite "vctx" {
    pnameIsTheCrateName = assay.eq pkg.pname crate.name;
    versionIsTheCrateVersion = assay.eq pkg.version crate.version;
    usesBuildRustPackage = assay.eq (pkg ? cargoDeps && pkg ? cargoBuildType) true;
    vendorsFromCargoLock = assay.eq (pkg.cargoHash or null) null;
    standaloneWorkspace = assay.eq (manifest.workspace or null) {};
    idEffectPinned = assay.eq manifest.dependencies.id_effect "=0.13.0";
    voltaicPinned = assay.eq [manifest.build-dependencies.voltaic-driver manifest.build-dependencies.voltaic-diag] ["=3.1.0" "=3.1.0"];

    # The direct dependencies are the runtime, the policy's globs, the walk, the pattern and
    # the wire: nothing that spawns processes or speaks HTTP.
    directDependencies = assay.eq (builtins.attrNames manifest.dependencies) ["globset" "id_effect" "ignore" "regex" "serde_json"];
    # No shell execution and no network: the source never reaches for a process or a socket.
    noProcessOrSocketInSource =
      assay.eq (map names ["process::Command" "std::net" "TcpStream" "UdpSocket" "TcpListener"]) [false false false false false];
    # ... and that search does see what is there.
    sourceSearchSees = assay.eq (map names ["serde_json::{Map, Value}" "no-such-token-in-vctx"]) [true false];
    allSourceIsVoltaic = assay.eq (builtins.sort builtins.lessThan sources) (builtins.sort builtins.lessThan (vlt ++ ["lib.rs" "main.rs"]));

    # This repository's .vctxignore keeps the game's generated data out of search, glob and
    # the code index, and names a directory that exists.
    ignoresGeneratedGameData = let
      dir = "features/games/wow-forever/WTF/";
      rules = lib.splitString "\n" (builtins.readFile ../../../.vctxignore);
    in
      assay.eq [(builtins.elem dir rules) (builtins.pathExists (../../.. + "/${dir}"))] [true true];

    mainProgram = assay.eq pkg.meta.mainProgram "vctx";
    linuxOnly =
      assay.eq [(builtins.all (lib.hasSuffix "-linux") pkg.meta.platforms) (builtins.elem "x86_64-linux" pkg.meta.platforms)] [true true];
  }
