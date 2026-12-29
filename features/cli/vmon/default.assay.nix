# Colocated suite for features/cli/vmon: the package it installs is
# Industrial/id_vmon's, through lib/id-v.nix (the root flake.lock's pin).
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;

  # The real module, evaluated.
  cfg = nixos.eval {modules = [./default.nix];};
  vmons = builtins.filter (p: (p.pname or "") == "vmon") cfg.environment.systemPackages;
in
  assay.suite "cli-vmon" {
    inSystemPackages = assay.eq (builtins.length vmons) 1;
    providesTheBinary = assay.eq (map (p: p.meta.mainProgram) vmons) ["vmon"];
  }
