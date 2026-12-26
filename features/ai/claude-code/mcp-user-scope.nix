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
# does not name are kept, except the retired ones (`retired` below): those are removed
# once mcp.json stops declaring them. A lean-ctx server left registered would write its
# hooks back into ~/.claude/settings.json at every start (#662).
#
# The declaration is ~/.claude/mcp.json where ~/.claude is the claude-setup
# checkout (drakkar), else ~/.dotfiles/.claude/mcp.json: the .claude-setup
# submodule vdeploy keeps at its pinned commit (muninn, #758), with no ~/.claude
# link needed. A user with neither is skipped. Besides every login, a path unit
# runs it whenever either file changes, so a claude-setup bump that adds a server
# reaches user scope with no hand step.
#
# Thin glue around the upstream CLI (jq + claude), so a shell application rather
# than a Voltaic tool: it makes no decision of its own beyond "differs or not".
{pkgs, ...}: let
  retired = ["lean-ctx" "roam-code"];
  register = pkgs.writeShellApplication {
    name = "claude-mcp-user-scope";
    runtimeInputs = [pkgs.claude-code pkgs.jq pkgs.coreutils];
    text = ''
      src="''${1:-}"
      if [ -z "$src" ]; then
          src="$HOME/.claude/mcp.json"
          [ -r "$src" ] || src="$HOME/.dotfiles/.claude/mcp.json"
      fi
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
      for name in ${toString retired}; do
          if jq -e --arg n "$name" '(.mcpServers // {}) | has($n)' "$src" >/dev/null; then
              continue
          fi
          if [ -r "$state" ] && jq -e --arg n "$name" '(.mcpServers // {}) | has($n)' "$state" >/dev/null; then
              claude mcp remove -s user "$name" >/dev/null </dev/null
              echo "$name: retired, removed"
          fi
      done
    '';
  };
in {
  environment.systemPackages = [register];

  systemd.user.services.claude-mcp-user-scope = {
    description = "Register claude-setup's MCP servers (~/.claude/mcp.json) at Claude Code's user scope";
    wantedBy = ["default.target"];
    # Either declaration ("|": any one of them suffices).
    unitConfig.ConditionPathExists = ["|%h/.claude/mcp.json" "|%h/.dotfiles/.claude/mcp.json"];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${register}/bin/claude-mcp-user-scope";
    };
  };

  # Re-register when a declaration changes (a claude-setup bump, or vdeploy
  # populating the submodule for the first time). The submodule's real path is
  # watched too: inotify does not see a file appear behind the ~/.dotfiles/.claude
  # symlink while its target directory does not exist yet (#758, seen on muninn).
  systemd.user.paths.claude-mcp-user-scope = {
    description = "Watch claude-setup's mcp.json for Claude Code's user-scope MCP servers";
    wantedBy = ["default.target"];
    pathConfig.PathChanged = ["%h/.claude/mcp.json" "%h/.dotfiles/.claude/mcp.json" "%h/.dotfiles/.claude-setup/.claude/mcp.json"];
  };
}
