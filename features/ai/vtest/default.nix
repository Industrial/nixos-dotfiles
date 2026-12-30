# vtest (Industrial/id_vtest, #1065): run only the tests a change reaches: select, run and mutate what the diff touches.
# Part of the id_v agent toolbelt (#1072). Installed only: claude-setup decides whether
# and how agents call it, and nothing here changes a setting or denies a built-in.
#
# The input is pinned to a release tag in flake.nix, and equilibrium moves that pin. Off on
# one host: `features.ai.vtest.enable = lib.mkForce false;`.
{pkgs, ...}: let
  vtest = import ../../../lib/id-v.nix pkgs "id_vtest";
in {
  environment.systemPackages = [vtest];
}
