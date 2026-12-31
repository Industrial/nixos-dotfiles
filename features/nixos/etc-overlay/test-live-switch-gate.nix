# One fleet host's suite for the etc-overlay live-switch gate (./test-live-switch.nix).
# Evaluates that host's test node twice, without and with the feature (no VM is booted
# here; `nix build .#checks.x86_64-linux.etc-overlay-live-switch[-<host>]` runs it), so the
# claims pin what the gate starts from, what it switches into, and that what it follows is
# read off that host's own config.
#
# One suite per host (./test-live-switch-<host>.assay.nix): all four hosts in one suite were
# eight NixOS evaluations in one `nix eval`, which peaked at 9.4 GiB.
#
# `expected` holds what differs between hosts; `expected.extra` adds claims over the host's
# facts.
hostname: expected: let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inputs = nixos.flakeInputs;
  pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
  test = import ./test-live-switch.nix {inherit pkgs inputs hostname;};
  base = test.nodes.machine;
  withOverlay = base.gh185.withOverlay.config;
  inherit (base.gh185) facts;
in
  assay.suite "etc-overlay-live-switch-test-${hostname}" ({
      # The gate boots this host's own config.
      isThisHost = assay.eq base.networking.hostName hostname;
      # Boots without the feature, and switches into the feature, not the bare option.
      bootsWithoutTheFeature = assay.eq [base.features.nixos.etc-overlay.enable base.system.etc.overlay.enable] [false false];
      entersTheFeature =
        assay.eq [withOverlay.features.nixos.etc-overlay.enable withOverlay.system.etc.overlay.enable withOverlay.system.etc.overlay.mutable] [true true true];
      # Leaving has to carry out, so the base generation holds the exit half.
      baseCarriesOut = assay.eq (base.system.activationScripts ? etcOverlayCarryOut) true;
      # Switchable without specialisations, and the overlay generation's VM is in the image.
      switchable = assay.eq [base.system.switch.enable withOverlay.system.switch.enable] [true true];
      overlayVmInTheStore = assay.eq (map (d: d.name) base.system.extraDependencies) [withOverlay.system.build.vm.name];
      noSelfReference = assay.eq withOverlay.system.extraDependencies [];
      # Two evaluations: no specialisations on top of the extension.
      noSpecialisations = assay.eq [base.specialisation withOverlay.specialisation] [{} {}];

      # What the gate follows, read off the host: the facts that differ between hosts.
      userDb = assay.eq facts.userDb expected.userDb;
      networkManager = assay.eq facts.networkmanager true;
      # Only hosts carrying the STIG identity watches check the audit trail.
      auditWatches = assay.eq (facts.auditWatches != []) expected.auditWatches;
      # vhealth only where the host runs it, as its own user.
      vhealth = assay.eq [facts.vhealth (base.users.users ? vhealth)] [expected.vhealth expected.vhealth];
      # Units a VM cannot run (vcache needs the tailnet, comin needs GitHub).
      offlineUnits = assay.eq facts.offline expected.offline;
    }
    // (expected.extra or (_: {})) facts)
