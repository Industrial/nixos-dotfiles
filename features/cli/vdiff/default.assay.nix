# Colocated suite for features/cli/vdiff: the package it installs is
# Industrial/id_vdiff's, from the flake input.
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;

  # The real module, evaluated.
  cfg = nixos.eval {modules = [./default.nix];};
  vdiffs = builtins.filter (p: (p.pname or "") == "vdiff") cfg.environment.systemPackages;
in
  assay.suite "cli-vdiff" {
    installsTheInput = assay.eq (map (p: p.outPath) vdiffs) [nixos.flakeInputs.id_vdiff.packages.x86_64-linux.default.outPath];

    inSystemPackages = assay.eq (builtins.length vdiffs) 1;
    providesTheBinary = assay.eq (map (p: p.meta.mainProgram) vdiffs) ["vdiff"];
  }
