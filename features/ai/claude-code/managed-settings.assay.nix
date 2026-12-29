# Colocated suite for features/ai/claude-code/managed-settings.nix: the credential
# guard in Claude Code's managed settings, on every host with claude-code (#758).
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  system = nixos.evalSystem {modules = [./default.nix];};
  cfg = system.config;
  etc = cfg.environment.etc."claude-code/managed-settings.json" or null;
  drv = etc.source;
in
  assay.suite "claude-code-managed-settings" {
    # Claude Code's managed-settings path on Linux, installed with claude-code itself.
    installedWithClaudeCode = assay.eq (etc != null) true;
    # The hook is vctx's, by store path (no PATH lookup), and fails closed.
    hookIsVctxsByStorePath = assay.eq (builtins.match "/nix/store/[^ ]+-id_vctx-[^ ]+/bin/vctx hook pre-tool-use \\|\\| \\{.*exit 2; }" drv.hook != null) true;
    # claude-setup's matcher: native read tools, Bash, Monitor, WebFetch and every MCP tool.
    everyReadPath = assay.eq drv.matcher "Read|Grep|Glob|LS|Bash|Monitor|WebFetch|NotebookRead|mcp__.*";
    # The deny rules are rendered from the same vctx's policy, never a second list.
    rulesFromVctxExport = assay.eq (nixos.lib.hasInfix "vctx export read-rules" drv.buildCommand) true;
    # The file is validated when built: an unparseable one would stop every session.
    validatedWhenBuilt = assay.eq (nixos.lib.hasInfix "jq -e" drv.buildCommand) true;
  }
