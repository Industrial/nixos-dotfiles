# oomkiller: SIGKILL the operator's largest process once system memory use reaches 90%.
#
# The daemon, its package and its unit come from Industrial/id_voomkiller (#875): its
# NixOS module defines `services.id_voomkiller` and the `oomkiller.service` unit. This
# feature only says whose processes it guards. The input is pinned to a release tag in
# flake.nix, and equilibrium moves that pin.
{
  inputs,
  settings,
  ...
}: {
  imports = [inputs.id_voomkiller.nixosModules.default];

  services.id_voomkiller = {
    enable = true;
    user = settings.username;
  };
}
