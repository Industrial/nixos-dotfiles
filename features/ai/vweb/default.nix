# vweb (Industrial/id_vweb, #1067): web search and fetch for agents, SearXNG results and readable, redacted Markdown pages over MCP.
# Part of the id_v agent toolbelt (#1072). Installed only: claude-setup decides whether
# and how agents call it, and nothing here changes a setting or denies a built-in.
#
# The input is pinned to a release tag in flake.nix, and equilibrium moves that pin. Off on
# one host: `features.ai.vweb.enable = lib.mkForce false;`.
{pkgs, ...}: let
  vweb = import ../../../lib/id-v.nix pkgs "id_vweb";
in {
  environment.systemPackages = [vweb];
}
