# Colocated suite: systemPackages lands vnixq from the id_vnixq flake.
let
  assay = import ./../../../common/assay/default.nix;
  pkgs = {stdenv.hostPlatform.system = "x86_64-linux";};
  inputs = {
    id_vnixq.packages.x86_64-linux.default = "vnixq";
  };
  mod = import ./default.nix {inherit pkgs inputs;};
in
  assay.suite "vnixq" {
    systemPackages = assay.eq mod.environment.systemPackages ["vnixq"];
  }
