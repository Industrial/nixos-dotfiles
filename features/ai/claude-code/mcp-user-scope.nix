# claude-setup's .claude/mcp.json applied to Claude Code's user scope at login (#663).
#
# mcp.json is documentation to Claude Code itself: sessions outside a repository
# with its own .mcp.json get their MCP servers from the user-scope mcpServers in
# ~/.claude.json, which were added by hand per host (vctx, #355). This oneshot
# makes mcp.json the source: every server it declares is registered at user scope
# with `claude mcp add-json -s user`, so a new server needs no hand step per host.
#
# Idempotent and quiet: a server whose user-scope entry already equals the
# declaration is left alone, so ~/.claude.json (which running sessions also write)
# is rewritten only when mcp.json changed. Servers registered by hand that mcp.json
# does not name are kept. A user without ~/.claude/mcp.json is skipped.
#
# Thin glue around the upstream CLI (jq + claude), so a shell application rather
# than a Voltaic tool: it makes no decision of its own beyond "differs or not".
{pkgs, ...}: let
  register = pkgs.writeShellApplication {
    name = "claude-mcp-user-scope";
    runtimeInputs = [pkgs.claude-code pkgs.jq pkgs.coreutils];
    text = ''
      src="''${1:-$HOME/.claude/mcp.json}"
      state="$HOME/.claude.json"
      if [ ! -r "$src" ]; then
          echo "claude-mcp-user-scope: no $src, nothing to register"
          exit 0
      fi
      # The shape `claude mcp add-json` stores for a stdio server, so a declaration and
      # its registration compare equal.
      norm='if has("command") then {type: "stdio", args: [], env: {}} + . else . end'
      jq -r '.mcpServers // {} | keys[]' "$src" | while IFS= read -r name; do
          want="$(jq -cS --arg n "$name" ".mcpServers[\$n] | $norm" "$src")"
          have=""
          if [ -r "$state" ]; then
              have="$(jq -cS --arg n "$name" ".mcpServers[\$n] // empty | $norm" "$state")"
          fi
          if [ "$want" = "$have" ]; then
              echo "$name: up to date"
              continue
          fi
          if [ -n "$have" ]; then
              claude mcp remove -s user "$name" >/dev/null </dev/null
          fi
          claude mcp add-json -s user "$name" "$want" >/dev/null </dev/null
          echo "$name: registered"
      done
    '';
  };
in {
  environment.systemPackages = [register];

  systemd.user.services.claude-mcp-user-scope = {
    description = "Register claude-setup's MCP servers (~/.claude/mcp.json) at Claude Code's user scope";
    wantedBy = ["default.target"];
    unitConfig.ConditionPathExists = "%h/.claude/mcp.json";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${register}/bin/claude-mcp-user-scope";
    };
  };
}
