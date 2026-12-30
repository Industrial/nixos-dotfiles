# vvcs (Industrial/id_vvcs, #1069): version control for many agents sharing one checkout: path-exact commits, an operation log with undo, worktrees.
# Part of the id_v agent toolbelt (#1072). Installed only: claude-setup decides whether
# and how agents call it, and nothing here changes a setting or denies a built-in.
#
# The input is pinned to a release tag in flake.nix, and equilibrium moves that pin. Off on
# one host: `features.ai.vvcs.enable = lib.mkForce false;`.
{pkgs, ...}: let
  vvcs = import ../../../lib/id-v.nix pkgs "id_vvcs";
in {
  environment.systemPackages = [vvcs];
}
