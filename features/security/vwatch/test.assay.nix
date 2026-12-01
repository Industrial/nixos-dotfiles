# Colocated suite for features/security/vwatch/test.nix (#348). Evaluates the test's node;
# no VM is booted here (`nix build .#checks.x86_64-linux.vwatch-vm` runs it).
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;

  test = import ./test.nix {inherit pkgs;};
  m = test.nodes.machine;
in
  assay.suite "vwatch-vm-test" {
    named = assay.eq test.name "vm-test-run-vwatch-vm";
    # mimir's hardening (auditd is one of base-safe's controls).
    stigBaseSafe = assay.eq m.security.auditd.enable true;
    # The boot generation has no vwatch: the specialisation switches it in live.
    bootsWithout = assay.eq [m.features.security.vwatch.enable (m.systemd.services ? vwatch)] [false false];
    switchesIn = assay.eq m.specialisation.vwatch.configuration.vmtest.vwatch true;
    stubUpstreams = assay.eq [m.features.security.vwatch.stig.base m.features.security.vwatch.githubApi] ["http://127.0.0.1:8080/zip" "http://127.0.0.1:8080/api"];
  }
