# vdiff diffs the packages between two Nix closures or system generations,
# nvd's output read straight from the store database (Industrial/id_vdiff).
# Binary: vdiff. `vdiff --generations system` diffs the last two generations.
#
# The input is pinned to a release tag in flake.nix, and equilibrium moves that pin.
{
  inputs,
  pkgs,
  ...
}: {
  environment.systemPackages = [
    inputs.id_vdiff.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];
}
