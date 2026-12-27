# vpilot (Industrial/id_vpilot): a user daemon that drives the operator's real, interactive
# Claude Code sessions, on the host or (with `vpilot start --slot N`) in an agent microVM
# through vagent (../agent-vm), and serves them on `$XDG_RUNTIME_DIR/vpilot/api.sock`
# (0600) to the CLI and to Atlas. It adds no model calls, MCP servers, tools or prompt text
# to a session: input goes in through the terminal, events come out of hooks and the
# transcript. Session facts (sessions, turns, tool calls, permission requests) are appended
# to ~/.local/state/vpilot/facts.jsonl.
#
# The input is pinned to a release tag in flake.nix, and equilibrium moves that pin.
#
# Probe (no root): `systemctl --user status vpilot`; `vpilot ls`.
# Off on one host: `features.ai.vpilot.enable = lib.mkForce false;`.
{
  inputs,
  pkgs,
  ...
}: {
  imports = [inputs.id_vpilot.nixosModules.default];

  services.id_vpilot = {
    enable = true;
    autoStart = true;
    claude = "${pkgs.claude-code}/bin/claude";
    facts = "%h/.local/state/vpilot/facts.jsonl";
  };
}
