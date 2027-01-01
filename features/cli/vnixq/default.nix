# vnixq — JSON/attrpath queries and store path-info CLI (also nixstore's path-info) (github:Industrial/id_vnixq, formerly assay's nixq).
{
  pkgs,
  inputs,
  ...
}: {
  environment.systemPackages = [
    inputs.id_vnixq.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];
}
