# vscript (Industrial/id_vscript, #1061): code mode, one short Voltaic script over vctx, vrun, git and gh that returns only its result.
# Part of the id_v agent toolbelt (#1072). Installed only: claude-setup decides whether
# and how agents call it, and nothing here changes a setting or denies a built-in.
#
# The input is pinned to a release tag in flake.nix, and equilibrium moves that pin. Off on
# one host: `features.ai.vscript.enable = lib.mkForce false;`.
{pkgs, ...}: let
  vscript = import ../../../lib/id-v.nix pkgs "id_vscript";
in {
  environment.systemPackages = [vscript];
}
