# vaudit as a Nix package (buildRustPackage, dependencies vendored from the checked-in
# Cargo.lock). build.rs compiles src/*.vlt with Voltaic as a library, so no voltaic binary
# is needed here.
{
  lib,
  rustPlatform,
}:
rustPlatform.buildRustPackage {
  pname = "vaudit";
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
    description = "Audit log summaries for STIG evidence: per rule key and per day, as node_exporter textfile metrics and a bounded evidence store";
    license = lib.licenses.mit;
    mainProgram = "vaudit";
    platforms = lib.platforms.linux;
  };
}
