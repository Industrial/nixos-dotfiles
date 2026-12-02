# The credential guard as a host property (#758): Claude Code's managed settings.
#
# claude-setup carries the guard in ~/.claude/settings.json: the PreToolUse hook
# `vctx hook pre-tool-use` and the Read(...) deny rules `vctx export read-rules`
# renders (#660). That only holds where ~/.claude is the claude-setup checkout. A
# host where it is not (muninn: vdeploy synced ~/.dotfiles without its submodules,
# and ~/.claude was a plain state directory) ran sessions with neither.
#
# /etc/claude-code/managed-settings.json is the top of Claude Code's settings
# precedence: every session on the host loads it, whatever ~/.claude holds, and
# --setting-sources, a user's disableAllHooks or a project's settings cannot drop
# it. Wherever claude-code is installed (this feature), so is the guard.
#
# The same single policy source: the rules are `vctx export read-rules` of the
# vctx this host runs, rendered at build time, and the hook is that vctx's. Where
# claude-setup's settings are also live (drakkar), both copies judge each call
# identically (claude-setup's test-hooks.sh checks its rules against the same
# export), at about 3 ms a call.
#
# Claude Code refuses to start on a managed-settings file it cannot parse, so the
# file is validated with jq when it is built. Rollback: revert the commit that
# added this file; claude-setup's copy stays where ~/.claude is linked.
{pkgs, ...}: let
  vctx = pkgs.callPackage ../../../rust/tools/vctx/default.nix {};

  # claude-setup's matcher (settings.json): every read path, native and MCP.
  matcher = "Read|Grep|Glob|LS|Bash|Monitor|WebFetch|NotebookRead|mcp__.*";

  # Fails closed: a vctx that is missing, broken or exits non-zero refuses the call.
  hook = "${vctx}/bin/vctx hook pre-tool-use || { echo 'Credential guard (managed settings): vctx hook pre-tool-use failed. Refused (fail closed).' >&2; exit 2; }";

  managed =
    pkgs.runCommand "claude-code-managed-settings.json" {
      nativeBuildInputs = [vctx pkgs.jq];
      inherit matcher hook;
    } ''
      export HOME="$TMPDIR"
      vctx export read-rules >rules.txt
      [ "$(wc -l <rules.txt)" -gt 0 ]
      jq -n --rawfile rules rules.txt --arg matcher "$matcher" --arg hook "$hook" '{
        permissions: {deny: ($rules | split("\n") | map(select(length > 0)))},
        hooks: {PreToolUse: [{matcher: $matcher, hooks: [{type: "command", command: $hook, timeout: 10}]}]}
      }' >"$out"
      jq -e '.permissions.deny | length > 0' "$out" >/dev/null
    '';
in {
  environment.etc."claude-code/managed-settings.json".source = managed;
}
