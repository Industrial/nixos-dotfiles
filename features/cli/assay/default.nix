# assay — Nix unit testing CLI (from github:Industrial/id_vassay).
{
  pkgs,
  inputs,
  ...
}: {
  environment.systemPackages = [
    inputs.assay.packages.${pkgs.stdenv.hostPlatform.system}.assay
  ];
}
