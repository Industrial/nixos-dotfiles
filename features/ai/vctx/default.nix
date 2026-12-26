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
# The code index (#661), which replaces roam-code: `index` builds it (incremental,
# stored under ~/.cache/vctx/index), and `symbols`, `uses`, `deps` and `impact`
# answer from it. Every answer first compares the index with the work tree (mtime,
# then content hash) and a stale index is refused unless the caller passes
# stale=true. The walk is the policy's: denied paths are never indexed, and the ones
# held back are audited. `vctx index` does the same from a shell.
#
# The same policy is the one credential list for every agent read path (#660):
# `vctx export read-rules|sandbox` renders it as claude-setup's native Read(...) deny
# rules and sandbox entries, and `vctx hook pre-tool-use` is claude-setup's PreToolUse
# hook on every Bash, native and MCP tool call (it replaced guard-credential-reads.sh
# and credential-paths.txt). That hook runs `vctx` from PATH, so this package must be
# live on a host before a claude-setup that calls it is.
#
# From a shell (#662): `vctx read|search|tree|glob|symbols|uses|deps|impact` are the
# MCP tools, same policy, audit line and caps. Three hooks take over what lean-ctx's
# hooks did for reads, once claude-setup calls them: `vctx hook pre-tool-use --rewrite`
# (a plain cat, sed -n, grep, ls, ... in Bash becomes the vctx command for it; without
# the flag the hook only guards), `vctx hook post-tool-use` on Read (an unchanged
# re-read is one line) and `vctx hook pre-compact` (forgets those reads).
# `.vctxignore` at a repository's root names what search, glob and the index leave out.
#
# Imported by features/ai/claude-code, like the other MCP servers its harness
# declares. The rollback for the take-over lives in claude-setup (revert its
# take-over commit); this package stays installed either way.
{pkgs, ...}: let
  vctx = pkgs.callPackage ../../../rust/tools/vctx/default.nix {};
in {
  environment.systemPackages = [vctx];
}
