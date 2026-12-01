# vctx (rust/tools/vctx, #355): our own read, search, tree and glob for agents, an
# MCP server over stdio (`vctx mcp`). Declared as the `vctx` server in
# .claude-setup/.claude/mcp.json and the root .mcp.json; it takes over lean-ctx's
# ctx_read, ctx_search, ctx_tree and ctx_glob on the default agent path.
#
# Every path goes through one policy: built-in deny globs for credentials and keys
# (~/.ssh, ~/.gnupg, ~/.config/gh, ~/.config/sops, ~/.lean-ctx, *.pem, *.key, .env, …),
# which a policy file (~/.config/vctx/policy.json) can extend but never shrink, and
# allowed roots. Each call writes one audit line (tool, decision, paths; never
# contents) to ~/.local/state/vctx/audit.jsonl, which is itself denied. vctx has no
# tool that runs a command or opens a connection. `vctx check PATH` and `vctx policy`
# show the policy's decisions from a shell.
#
# Imported by features/ai/claude-code, like the other MCP servers its harness
# declares. The rollback for the take-over lives in claude-setup (revert its
# take-over commit); this package stays installed either way.
{pkgs, ...}: let
  vctx = pkgs.callPackage ../../../rust/tools/vctx/default.nix {};
in {
  environment.systemPackages = [vctx];
}
