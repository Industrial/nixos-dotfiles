# Colocated suite for features/nix/vci/test.nix, the VM test of the fleet CI (GH-242).
# Evaluates the test's nodes, so the claims are about the machines under test; no VM is
# booted here (`nix build .#checks.x86_64-linux.vci-vm` runs it).
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;
  inherit (pkgs) lib;

  test = import ./test.nix {inherit pkgs;};
  inherit (test.nodes) cache;
  on = cache.specialisation.vci.configuration;
  scanning = cache.specialisation.vci-scan.configuration;
  scanExec = scanning.systemd.services.vci.serviceConfig.ExecStart;
in
  assay.suite "vci-vm-test" {
    named = assay.eq test.name "vm-test-run-vci-vm";
    # Booted WITHOUT vci, switched into it live by the specialisation.
    bootsWithout = assay.eq [cache.systemd.services.vci.enable on.systemd.services.vci.enable] [false true];
    # A restricted daemon, as on every host: vci is allowed, never trusted.
    restrictedLikeTheFleet = assay.eq (lib.sort lib.lessThan on.nix.settings.allowed-users) ["@wheel" "vci"];
    # The cache serves its store: vcache on the node that builds.
    cacheServes = assay.eq on.systemd.services.vcache.enable true;
    # The forge is local: no network.
    localForge = assay.eq [on.features.nix.vci.url on.features.nix.vci.pullsUrl] ["file:///srv/repo.git" "file:///srv/pulls.json"];
    statusesOff = assay.eq on.features.nix.vci.statusTokenFile null;
    # GH-287: the test's own host is the second of `hosts`, so the order really changes.
    ownHostSecondInHosts = assay.eq [on.features.nix.vci.hosts on.features.nix.vci.ownHost] [["alpha" "beta"] "beta"];
    # veval (GH-243): the cache serves vci's records from vci's state directory.
    servesVevalRecords = assay.eq (on.systemd.services.vcache.environment.VCACHE_VEVAL_DIR or null) "/var/lib/vci/veval";
    # The CVE scan (#345): off in `vci`, on in `vci-scan` (switched into and out of live),
    # for alpha only, with stub scanners and a local KEV feed (no network in the VM).
    scanOnlyInItsSpecialisation = assay.eq [on.features.nix.vci.scan.enable scanning.features.nix.vci.scan.enable (lib.hasInfix "--scan-host" on.systemd.services.vci.serviceConfig.ExecStart)] [false true false];
    scansOneHostOfTwo = assay.eq [scanning.features.nix.vci.scan.hosts (lib.hasInfix "--scan-host alpha" scanExec) (lib.hasInfix "--scan-host beta" scanExec)] [["alpha"] true false];
    stubScannersLocalFeed = assay.eq [(lib.hasInfix "-sbomnix" scanning.features.nix.vci.scan.sbomnix) (lib.hasInfix "-vulnxscan" scanning.features.nix.vci.scan.vulnxscan) scanning.features.nix.vci.scan.kevUrl] [true true "file:///srv/kev.json"];
  }
