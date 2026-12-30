# vdap (Industrial/id_vdap, #1070): a debugger for agents, DAP sessions (lldb-dap, voltaic dap) driven over MCP.
# Part of the id_v agent toolbelt (#1072). Installed only: claude-setup decides whether
# and how agents call it, and nothing here changes a setting or denies a built-in.
#
# The input is pinned to a release tag in flake.nix, and equilibrium moves that pin. Off on
# one host: `features.ai.vdap.enable = lib.mkForce false;`.
{pkgs, ...}: let
  vdap = import ../../../lib/id-v.nix pkgs "id_vdap";
in {
  environment.systemPackages = [vdap];
}
