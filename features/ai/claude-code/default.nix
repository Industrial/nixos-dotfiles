# Claude Code - Agentic coding tool from Anthropic.
#
# System-wide harness. ~/.claude is a symlink to ./.claude (bin/link-files-nixos),
# mirroring the layout this repo uses for agent harnesses. The payload carries the
# settings, the MCP server declarations, the command and skill rosters, and the
# id-workflow plugin marketplace under .claude/harness.
#
# The MCP servers .claude/mcp.json declares are provided by the sibling features
# imported below, so enabling claude-code alone is enough for the harness to work.
#
# roam-code is no longer one of them (#661): vctx's code index took code questions
# over, and claude-setup denies roam's tools. The way back is the catalog feature
# `features.ai.roam-code.enable = true` together with reverting the claude-setup
# take-over commit.
#
# lean-ctx left the same way (#662): vctx took its reads and its hooks, vrun its shell
# compression, native Edit and Write its writes. The way back is
# `features.ai.lean-ctx.enable = true` together with reverting the claude-setup commit.
{pkgs, ...}: {
  imports = [
    # Registers .claude/mcp.json's servers at user scope at login (#663).
    ./mcp-user-scope.nix
    # The credential guard in /etc/claude-code/managed-settings.json (#758).
    ./managed-settings.nix
    ../context7
    ../maestro
    ../mcp-searxng
    ../vctx
    ../vrun
  ];

  environment = {
    systemPackages = with pkgs; [
      claude-code

      # id-workflow hooks and the statusline shell out to these.
      bash
      git
      jq

      # The interpreter the uvx-launched MCP servers (fetch, git, time in
      # .mcp.json) run on. Without a system python, uv downloads a generic-linux
      # CPython that NixOS cannot exec (stub-ld, exit 127), and the servers die
      # with "Connection closed". .mcp.json pins UV_PYTHON_PREFERENCE=only-system
      # and UV_PYTHON_DOWNLOADS=never so uv picks this one.
      python3

      # Claude Code's Bash sandbox (claude-setup #6): bubblewrap isolates each command in
      # namespaces, socat bridges it to the host-side network proxy that applies the domain
      # allowlist. Without them, failIfUnavailable refuses to start a sandboxed session.
      bubblewrap
      socat

      # MCP servers the root .mcp.json starts, as Nix binaries instead of `uvx` packages that
      # resolved a floating version at every session start (claude-setup #7).
      mcp-server-fetch
      mcp-server-git
      mcp-server-time
    ];
  };
}
