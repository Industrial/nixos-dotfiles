# Colocated suite for features/network/vwebbrowser/test-live-switch.nix, the default
# browser's live-switch gate (#492). Evaluates the test's node (no VM is booted here;
# `nix build .#checks.x86_64-linux.vwebbrowser-live-switch` runs it): drakkar's own
# config, booted without the default, switched into it and back.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inputs = nixos.flakeInputs;
  pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
  test = import ./test-live-switch.nix {inherit pkgs inputs;};
  base = test.nodes.machine;
  on = base.vwb492.withDefault.config;
in
  assay.suite "vwebbrowser-live-switch-test" {
    named = assay.eq test.name "vm-test-run-vwebbrowser-live-switch";
    # drakkar's real configuration (its STIG and hardening), not a stub.
    drakkarsOwnConfig = assay.eq [base.networking.hostName on.networking.hostName] ["drakkar" "drakkar"];
    browserInstalled = assay.eq [base.features.network.vwebbrowser.enable on.features.network.vwebbrowser.enable] [true true];
    librewolfInstalled = assay.eq [base.features.network.firefox.enable on.features.network.firefox.enable] [true true];
    # Boots without the default and switches into it.
    bootsWithoutTheDefault = assay.eq base.features.network.vwebbrowser.default false;
    entersTheDefault = assay.eq [on.features.network.vwebbrowser.default on.xdg.mime.defaultApplications."x-scheme-handler/https"] [true "io.github.Industrial.vwebbrowser.desktop"];
    # drakkar as it runs: /etc is the overlay in both generations.
    etcOverlayAsOnDrakkar = assay.eq [base.system.etc.overlay.enable on.system.etc.overlay.enable] [true true];
    switchable = assay.eq [base.system.switch.enable on.system.switch.enable] [true true];
    targetInTheStore = assay.eq (map (d: d.name) base.system.extraDependencies) [on.system.build.toplevel.name];
    noSelfReference = assay.eq on.system.extraDependencies [];
    # No sops-held password in the VM (no age key, #1047): a stand-in, in both generations.
    standInPassword =
      assay.eq (map (c: [c.features.security.sops.operatorPassword.enable c.users.users.tom.hashedPasswordFile c.users.users.tom.initialPassword]) [base on])
      [[false null "vwb492-stand-in"] [false null "vwb492-stand-in"]];
  }
