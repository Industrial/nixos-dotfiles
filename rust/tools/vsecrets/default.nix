# vsecrets as a Nix package (buildRustPackage, dependencies vendored from the
# checked-in Cargo.lock). build.rs compiles src/*.vlt with Voltaic as a library,
# so no voltaic binary is needed here.
{
  lib,
  rustPlatform,
}:
rustPlatform.buildRustPackage {
  pname = "vsecrets";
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
    description = "Secret lifecycle over sops-nix: declared rotation and expiry, and who can read each decrypted secret, without decrypting anything";
    license = lib.licenses.mit;
    mainProgram = "vsecrets";
    platforms = lib.platforms.linux;
  };
}
