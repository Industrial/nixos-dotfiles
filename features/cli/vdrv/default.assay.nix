# Colocated suite: systemPackages lands vdrv from the id_vdrv flake.
let
  assay = import ./../../../common/assay/default.nix;
  pkgs = {stdenv.hostPlatform.system = "x86_64-linux";};
  inputs = {
    id_vdrv.packages.x86_64-linux.default = "vdrv";
  };
  mod = import ./default.nix {inherit pkgs inputs;};
in
  assay.suite "vdrv" {
    systemPackages = assay.eq mod.environment.systemPackages ["vdrv"];
  }
