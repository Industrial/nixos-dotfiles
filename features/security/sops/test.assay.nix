# Colocated suite for features/security/sops/test.nix. Evaluates the test's nodes (no VM is
# booted here; `nix build .#checks.x86_64-linux.sops-vm-<mode>` runs them), so these claims
# pin what each VM is: the host's own configuration, the activation path it exercises, the
# /etc overlay on, the canary as declared, and the specialisation that switches it out.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inputs = nixos.flakeInputs;
  pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;

  testFor = mode: import ./test.nix {inherit pkgs inputs mode;};
  perl = (testFor "perl").nodes.machine;
  userborn = (testFor "userborn").nodes.machine;
  off = m: m.specialisation.off.configuration;
in
  assay.suite "sops-vm-test" {
    named = assay.eq (map (m: (testFor m).name) ["perl" "userborn"]) ["vm-test-run-sops-vm-perl" "vm-test-run-sops-vm-userborn"];

    # The hosts' own configurations, each on its own activation path.
    perlIsMuninn = assay.eq [perl.networking.hostName perl.sops.useSystemdActivation] ["muninn" false];
    userbornIsDrakkar =
      assay.eq [userborn.networking.hostName userborn.services.userborn.enable userborn.sops.useSystemdActivation] ["drakkar" true true];
    perlUsesTheActivationScript =
      assay.eq [(perl.system.activationScripts ? setupSecrets) (perl.systemd.services ? sops-install-secrets)] [true false];
    userbornUsesTheUnit =
      assay.eq [(userborn.systemd.services ? sops-install-secrets) (userborn.system.activationScripts ? setupSecrets)] [true false];
    overlayOnBoth = assay.eq (map (m: m.system.etc.overlay.enable) [perl userborn]) [true true];
    # muninn's STIG test-host set is in the perl node: the real hardening.
    perlCarriesTheTestHostProfile = assay.eq perl.security.stig.profile "test-host";

    # The canary as the feature declares it.
    canaryAsDeclared =
      assay.eq (map (m: {inherit (m.sops.secrets.canary) owner mode path;}) [perl userborn])
      (map (_: {
        owner = "tom";
        mode = "0400";
        path = "/run/secrets/canary";
      }) [1 2]);
    # The switch-out target only turns the canary off (forced); the feature stays on.
    offTurnsTheCanaryOff = assay.eq (map (m: (off m).features.security.sops.canary.enable) [perl userborn]) [false false];
  }
