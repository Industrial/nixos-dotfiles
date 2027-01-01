# Colocated suite: systemPackages lands vnixfetch from the id_vnixfetch flake.
let
  assay = import ./../../../common/assay/default.nix;
  pkgs = {stdenv.hostPlatform.system = "x86_64-linux";};
  inputs = {
    id_vnixfetch.packages.x86_64-linux.default = "vnixfetch";
  };
  mod = import ./default.nix {inherit pkgs inputs;};
in
  assay.suite "vnixfetch" {
    systemPackages = assay.eq mod.environment.systemPackages ["vnixfetch"];
  }
