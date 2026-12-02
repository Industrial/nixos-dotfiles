# vleak as a Nix package (buildRustPackage, dependencies vendored from the
# checked-in Cargo.lock). build.rs compiles src/*.vlt with Voltaic as a library,
# so no voltaic binary is needed here.
#
# The rules are data, installed beside the binary in share/vleak (vleak's default
# `--rules`): gitleaks' own default configuration, taken from the source of the
# gitleaks nixpkgs pins (the same rule set CI's gitleaks jobs apply to the repo),
# then vleak's overlay, rules/vleak.toml.
#
# vleak takes nix-store-core as a path dependency (`../nix-store-core`), so the
# source is rooted at rust/tools and holds both crates; cargoRoot and
# buildAndTestSubdir point the build at this one.
{
  lib,
  rustPlatform,
  gitleaks,
}:
rustPlatform.buildRustPackage {
  pname = "vleak";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./..;
    fileset = lib.fileset.unions [
      ./Cargo.toml
      ./Cargo.lock
      ./build.rs
      ./src
      ./rules
      ./testdata
      ../nix-store-core/Cargo.toml
      ../nix-store-core/build.rs
      ../nix-store-core/src
    ];
  };

  cargoRoot = "vleak";
  buildAndTestSubdir = "vleak";
  cargoLock.lockFile = ./Cargo.lock;

  # rusqlite builds its bundled SQLite (libsqlite3-sys); see rust/tools/vverify.
  dontCargoUseSystemLibs = true;

  postInstall = ''
    install -Dm444 ${gitleaks.src}/config/gitleaks.toml $out/share/vleak/gitleaks.toml
    install -Dm444 vleak/rules/vleak.toml $out/share/vleak/vleak.toml
  '';

  # The rules as installed load, and the default rule files are found.
  doInstallCheck = true;
  installCheckPhase = ''
    $out/bin/vleak rules | grep -q '"rules":[1-9]'
  '';

  passthru.gitleaksVersion = gitleaks.version;

  meta = {
    description = "Credential scanning of the world-readable Nix store with gitleaks' rules, findings without the secret";
    license = lib.licenses.mit;
    mainProgram = "vleak";
    platforms = lib.platforms.linux;
  };
}
