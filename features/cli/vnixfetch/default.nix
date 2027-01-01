# vnixfetch — fixed-output fetch / hash verify CLI (github:Industrial/id_vnixfetch, formerly assay's nixfetch).
{
  pkgs,
  inputs,
  ...
}: {
  environment.systemPackages = [
    inputs.id_vnixfetch.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];
}
