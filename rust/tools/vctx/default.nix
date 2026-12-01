# vctx as a Nix package (buildRustPackage, dependencies vendored from the
# checked-in Cargo.lock). build.rs compiles src/*.vlt with Voltaic as a library,
# so no voltaic binary is needed here. Installed by features/ai/vctx.
{
  lib,
  rustPlatform,
}:
rustPlatform.buildRustPackage {
  pname = "vctx";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./Cargo.toml
      ./Cargo.lock
      ./build.rs
      ./src
    ];
  };

  cargoLock.lockFile = ./Cargo.lock;

  meta = {
    description = "Policy-enforcing read, search, tree and glob for agents, as an MCP server over stdio";
    license = lib.licenses.mit;
    mainProgram = "vctx";
    platforms = lib.platforms.linux;
  };
}
