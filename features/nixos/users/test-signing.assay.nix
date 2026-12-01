# Colocated suite for features/nixos/users/test-signing.nix (#342). Evaluates the test's
# nodes (no VM is booted here; `nix build .#checks.x86_64-linux.store-signing-vm-<mode>`
# runs them), so these claims pin what each VM is: the host's own configuration with its
# real hardening, signing on with the operator trusted, and the two switch targets.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inputs = nixos.flakeInputs;
  pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
  inherit (pkgs) lib;

  testFor = mode: import ./test-signing.nix {inherit pkgs inputs mode;};
  perl = (testFor "perl").nodes.machine;
  userborn = (testFor "userborn").nodes.machine;
  both = f: map f [perl userborn];
  spec = name: m: m.specialisation.${name}.configuration;
in
  assay.suite "store-signing-vm-test" {
    named =
      assay.eq (map (m: (testFor m).name) ["perl" "userborn"])
      ["vm-test-run-store-signing-vm-perl" "vm-test-run-store-signing-vm-userborn"];

    perlIsMuninnOnActivationScripts =
      assay.eq [perl.networking.hostName perl.sops.useSystemdActivation] ["muninn" false];
    userbornIsDrakkarOnSystemdActivation =
      assay.eq [userborn.networking.hostName userborn.sops.useSystemdActivation] ["drakkar" true];
    perlCarriesTheTestHostProfile = assay.eq perl.security.stig.profile "test-host";
    wheelOnlyDaemonAccess = assay.eq (both (m: lib.elem "@wheel" m.nix.settings.allowed-users && !(lib.elem "*" m.nix.settings.allowed-users))) [true true];

    # The base: signing on, the operator trusted, the key from the fixture.
    signingOnOperatorTrusted =
      assay.eq (both (m: [m.features.hardening.storeSigning.enable (lib.elem "tom" m.nix.settings.trusted-users)])) [[true true] [true true]];
    keyFromTheFixture = assay.eq (both (m: lib.hasSuffix "store-signing-fixture/secrets.json" (toString m.sops.secrets.nix-store-signing-key.sopsFile))) [true true];
    fragmentUnitOnBoth = assay.eq (both (m: m.systemd.services ? nix-signing-conf)) [true true];

    # The switch targets.
    untrustedDropsTheOperator =
      assay.eq (both (m: lib.filter (u: u != "root") (spec "untrusted" m).nix.settings.trusted-users)) [[] []];
    oneSwitchTarget = assay.eq (both (m: builtins.attrNames m.specialisation)) [["untrusted"] ["untrusted"]];

    # The service users probed in the VM exist on the configuration that has them.
    serviceUsers = assay.eq [(userborn.users.users ? vci) (userborn.users.users ? vhealth) (perl.users.users ? vhealth)] [true true true];
  }
