# vdrv — derivation parse/project and store-path CLI (github:Industrial/id_vdrv, formerly assay's nixdrv).
{
  pkgs,
  inputs,
  ...
}: {
  environment.systemPackages = [
    inputs.id_vdrv.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];
}
