# vfim as a Nix package (buildRustPackage, dependencies vendored from the checked-in
# Cargo.lock). build.rs compiles src/*.vlt with Voltaic as a library, so no voltaic binary
# is needed here.
#
# vfim takes nix-store-core as a path dependency (`../nix-store-core`), so the source is
# rooted at rust/tools and holds both crates; cargoRoot and buildAndTestSubdir point the
# build at this one.
{
  lib,
  rustPlatform,
}:
rustPlatform.buildRustPackage {
  pname = "vfim";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./..;
    fileset = lib.fileset.unions [
      ./Cargo.toml
      ./Cargo.lock
      ./build.rs
      ./src
      ../nix-store-core/Cargo.toml
      ../nix-store-core/build.rs
      ../nix-store-core/src
    ];
  };

  cargoRoot = "vfim";
  buildAndTestSubdir = "vfim";
  cargoLock.lockFile = ./Cargo.lock;

  # nix-store-core's rusqlite builds its bundled SQLite (libsqlite3-sys). nixpkgs'
  # cargoUseSystemLibs hook would have it link a system libsqlite3 that is not among the
  # build inputs (`ld: cannot find -lsqlite3`); build the vendored sources instead.
  dontCargoUseSystemLibs = true;

  meta = {
    description = "File integrity monitoring outside the Nix store: a signed baseline of /etc and /boot, rechecked on a schedule, reported as JSON and node_exporter textfile metrics";
    license = lib.licenses.mit;
    mainProgram = "vfim";
    platforms = lib.platforms.linux;
  };
}
