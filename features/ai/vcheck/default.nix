# vcheck (Industrial/id_vcheck, #1064): diagnostics after each edit, without a language server; `vcheck hook post-tool-use` is a Claude Code PostToolUse hook.
# Part of the id_v agent toolbelt (#1072). Installed only: claude-setup decides whether
# and how agents call it, and nothing here changes a setting or denies a built-in.
#
# The input is pinned to a release tag in flake.nix, and equilibrium moves that pin. Off on
# one host: `features.ai.vcheck.enable = lib.mkForce false;`.
{pkgs, ...}: let
  vcheck = import ../../../lib/id-v.nix pkgs "id_vcheck";
in {
  environment.systemPackages = [vcheck];
}
