# Colocated suite for features/nix/vdeploy/test-attest.nix, the build-provenance VM test
# (#376). Evaluates the test's nodes, so the claims are about the machines under test; no VM
# is booted here (`nix build .#checks.x86_64-linux.vdeploy-attest-vm` runs it).
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;
  inherit (pkgs) lib;

  test = import ./test-attest.nix {inherit pkgs;};
  c = test.nodes.consumer;
  on = c.specialisation.enforce.configuration;
  exec = n: n.systemd.services.vdeploy.serviceConfig.ExecStart;
in
  assay.suite "vdeploy-attest-vm-test" {
    named = assay.eq test.name "vm-test-run-vdeploy-attest-vm";
    # Deploy mode, booting in warn; the `enforce` specialisation switches enforce in live.
    deployMode = assay.eq [c.features.nix.vdeploy.mode on.features.nix.vdeploy.mode] ["deploy" "deploy"];
    bootsInWarn = assay.eq [(lib.hasInfix "--attest warn" (exec c)) (lib.hasInfix "--attest enforce" (exec on))] [true true];
    trustsOnlyTheAttestKey = assay.eq c.features.nix.vdeploy.attest.keys ["test-attest-1:kbP3ZAY8gaPaKHWHLBSnctRra0aHhHFZtWTHsbA+BAY="];
    # Hardened as mimir is (STIG base-safe: auditd is one of its controls), restricted daemon.
    stigBaseSafe = assay.eq c.security.auditd.enable true;
    restrictedDaemon = assay.eq (builtins.elem "@wheel" c.nix.settings.allowed-users) true;
    # vci signs with the key as a credential; vcache serves its records.
    vciAttests = assay.eq (lib.hasInfix "--attest-key-file %d/attest-key" test.nodes.cache.systemd.services.vci.serviceConfig.ExecStart) true;
    cacheServesRecords = assay.eq (test.nodes.cache.systemd.services.vcache.environment.VCACHE_VATTEST_DIR or null) "/var/lib/vci/vattest";
  }
