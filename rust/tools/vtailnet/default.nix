# vtailnet as a Nix package (buildRustPackage, dependencies vendored from the
# checked-in Cargo.lock). build.rs compiles src/*.vlt with Voltaic as a library,
# so no voltaic binary is needed here. features/fleet/vtailnet.nix wraps it with
# the policy and the fleet facts of the deployed revision.
{
  lib,
  rustPlatform,
  cacert,
}:
rustPlatform.buildRustPackage {
  pname = "vtailnet";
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

  # id_effect_platform's reqwest reaches rustls and so aws-lc-sys, which builds its
  # vendored C sources; nixpkgs' cargoUseSystemLibs hook would have it link system
  # libraries that are not in the build inputs (as rust/tools/vfetch).
  dontCargoUseSystemLibs = true;

  # The live client's test talks to a loopback stub over plain HTTP, but reqwest loads
  # the system's CA certificates when the client is built, and the sandbox has none.
  nativeCheckInputs = [cacert];
  preCheck = ''
    export SSL_CERT_FILE=${cacert}/etc/ssl/certs/ca-bundle.crt
  '';

  meta = {
    description = "The tailnet policy: fetch, diff, validate, a lockout check of the fleet, and a guarded apply with automatic rollback";
    license = lib.licenses.mit;
    mainProgram = "vtailnet";
    platforms = lib.platforms.linux;
  };
}
