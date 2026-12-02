# roam-code — AI-native code intelligence MCP server (tree-sitter code graph).
# RETIRED (#661): vctx's code index (`symbols`, `uses`, `deps`, `impact`) replaced it, and
# claude-setup denies mcp__roam-code. This feature is the way back, off by default:
# `features.ai.roam-code.enable = true` installs `roam` again (then revert the
# claude-setup take-over commit so sessions declare and allow it).
{pkgs, ...}: {
  environment.systemPackages = [
    (pkgs.callPackage ./package.nix {})
  ];
}
