# vdocs (Industrial/id_vdocs, #1066): offline docs for exactly the crate versions in Cargo.lock, search and item over MCP.
# Part of the id_v agent toolbelt (#1072). Installed only: claude-setup decides whether
# and how agents call it, and nothing here changes a setting or denies a built-in.
#
# The input is pinned to a release tag in flake.nix, and equilibrium moves that pin. Off on
# one host: `features.ai.vdocs.enable = lib.mkForce false;`.
{pkgs, ...}: let
  vdocs = import ../../../lib/id-v.nix pkgs "id_vdocs";
in {
  environment.systemPackages = [vdocs];
}
