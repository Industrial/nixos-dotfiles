# Colocated suite for features/security/vleak/test.nix (#367). Evaluates the test's node;
# no VM is booted here (`nix build .#checks.x86_64-linux.vleak-vm` runs it).
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;

  test = import ./test.nix {inherit pkgs;};
  m = test.nodes.machine;
  source = builtins.readFile ./test.nix;
in
  assay.suite "vleak-vm-test" {
    named = assay.eq test.name "vm-test-run-vleak-vm";
    # muninn's hardening: the STIG test-host profile (base-safe's auditd among it).
    stigTestHost = assay.eq m.security.auditd.enable true;
    # The boot generation has no vleak: the specialisation switches it in live.
    bootsWithout = assay.eq [m.features.security.vleak.enable (m.systemd.services ? vleak)] [false false];
    switchesIn = assay.eq m.specialisation.vleak.configuration.vmtest.vleak true;
    smallBudget = assay.eq m.features.security.vleak.budget "256M";
    # The planted paths are in the closure, so the VM's database registers them.
    planted = assay.eq (map (p: p.name) m.system.extraDependencies) ["vleak-planted" "vleak-allowed-fixture" "vleak-expired-fixture" "vleak-clean"];
    # No credential literal in the file: each is assembled from pieces.
    # (`builtins.split` gives back the text whole, a list of one, when nothing matches.)
    noLiteralCredential = assay.eq (map (re: builtins.length (builtins.split re source)) ["ghp_[0-9a-zA-Z]{36}" "-----BEGIN [A-Z ]*PRIVATE KEY-----"]) [1 1];
  }
