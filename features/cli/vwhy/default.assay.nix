# Colocated suite for features/cli/vwhy: the package it installs is
# Industrial/id_vwhy's, through lib/id-v.nix (the root flake.lock's pin).
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;

  # The real module, evaluated.
  cfg = nixos.eval {modules = [./default.nix];};
  vwhys = builtins.filter (p: (p.pname or "") == "vwhy") cfg.environment.systemPackages;
in
  assay.suite "cli-vwhy" {
    inSystemPackages = assay.eq (builtins.length vwhys) 1;
    providesTheBinary = assay.eq (map (p: p.meta.mainProgram) vwhys) ["vwhy"];
  }
