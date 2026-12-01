# vposture as a Nix package (buildRustPackage, dependencies vendored from the
# checked-in Cargo.lock). build.rs compiles src/*.vlt with Voltaic as a library,
# so no voltaic binary is needed here.
{
  lib,
  rustPlatform,
}:
rustPlatform.buildRustPackage {
  pname = "vposture";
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
    description = "Per-host security scorecard: declared and observed posture, a never-regress gate and an exposure allowlist";
    license = lib.licenses.mit;
    mainProgram = "vposture";
    platforms = lib.platforms.linux;
  };
}
