# Colocated suite for features/security/sops/test-operator-password.nix (#341). Evaluates the
# test's nodes (no VM is booted here; `nix build .#checks.x86_64-linux.operator-password-vm-<mode>`
# runs them), so these claims pin what each VM is: the host's own configuration on its own
# user manager, the operator's hashedPasswordFile from sops, and the switch-out target.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inputs = nixos.flakeInputs;
  pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
  inherit (pkgs) lib;

  testFor = mode: import ./test-operator-password.nix {inherit pkgs inputs mode;};
  perl = (testFor "perl").nodes.machine;
  userborn = (testFor "userborn").nodes.machine;
  off = m: m.specialisation.off.configuration;
  both = f: map f [perl userborn];
  forUsers = userborn.systemd.services.sops-install-secrets-for-users;
in
  assay.suite "operator-password-vm-test" {
    named =
      assay.eq (map (m: (testFor m).name) ["perl" "userborn"])
      ["vm-test-run-operator-password-vm-perl" "vm-test-run-operator-password-vm-userborn"];

    perlIsMuninnOnPerl =
      assay.eq [perl.networking.hostName perl.services.userborn.enable perl.sops.useSystemdActivation] ["muninn" false false];
    userbornIsDrakkarOnUserborn =
      assay.eq [userborn.networking.hostName userborn.services.userborn.enable userborn.sops.useSystemdActivation] ["drakkar" true true];
    perlCarriesTheTestHostProfile = assay.eq perl.security.stig.profile "test-host";
    overlayOnBoth = assay.eq (both (m: m.system.etc.overlay.enable)) [true true];
    mutableUsersOnBoth = assay.eq (both (m: m.users.mutableUsers)) [true true];

    # The operator's password comes from the sops secret, decrypted before users exist.
    operatorHashFromSops =
      assay.eq (both (m: m.users.users.tom.hashedPasswordFile))
      ["/run/secrets-for-users/operator-password-hash" "/run/secrets-for-users/operator-password-hash"];
    secretIsForUsers = assay.eq (both (m: m.sops.secrets.operator-password-hash.neededForUsers)) [true true];
    # perl: the activation step runs before `users`; userborn: the unit runs before userborn,
    # at boot and when a live switch re-activates sysinit.
    perlDecryptsBeforeUsers = assay.eq (lib.elem "setupSecretsForUsers" perl.system.activationScripts.users.deps) true;
    userbornDecryptsBeforeUserborn =
      assay.eq [(lib.elem "userborn.service" forUsers.before) (lib.elem "userborn.service" forUsers.wantedBy)] [true true];
    userbornDecryptsOnReactivation = assay.eq (lib.elem "sysinit-reactivation.target" forUsers.requiredBy) true;

    rootCarriesTheLock =
      assay.eq (both (m: [m.users.users.root.hashedPassword m.users.users.root.hashedPasswordFile])) [["!" null] ["!" null]];

    # The switch-out target only turns the feature off.
    offHasNoPasswordFile = assay.eq (both (m: (off m).users.users.tom.hashedPasswordFile)) [null null];
    offDeclaresNoPasswordSecret = assay.eq (both (m: (off m).sops.secrets ? operator-password-hash)) [false false];
  }
