# vmem (Industrial/id_vmem, #1068): agent memory recalled on demand (BM25 recall, remember, lint, a prompt hook) over a Claude Code memory directory.
# Part of the id_v agent toolbelt (#1072). Installed only: claude-setup decides whether
# and how agents call it, and nothing here changes a setting or denies a built-in.
#
# The input is pinned to a release tag in flake.nix, and equilibrium moves that pin. Off on
# one host: `features.ai.vmem.enable = lib.mkForce false;`.
{pkgs, ...}: let
  vmem = import ../../../lib/id-v.nix pkgs "id_vmem";
in {
  environment.systemPackages = [vmem];
}
