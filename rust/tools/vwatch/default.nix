# vwatch as a Nix package (buildRustPackage, dependencies vendored from the
# checked-in Cargo.lock). build.rs compiles src/*.vlt with Voltaic as a library,
# so no voltaic binary is needed here. The tests (checkPhase) read their recorded
# upstream answers from tests/fixtures, so those are part of the source.
{
  lib,
  rustPlatform,
}:
rustPlatform.buildRustPackage {
  pname = "vwatch";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./Cargo.toml
      ./Cargo.lock
      ./build.rs
      ./src
      ./tests
    ];
  };

  cargoLock.lockFile = ./Cargo.lock;

  meta = {
    description = "Watches upstream security baselines (the Anduril NixOS STIG, OpenSSH, tracked upstreams) and reports each change once";
    license = lib.licenses.mit;
    mainProgram = "vwatch";
    platforms = lib.platforms.linux;
  };
}
