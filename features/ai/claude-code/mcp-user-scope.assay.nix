# Colocated suite for features/ai/claude-code/mcp-user-scope.nix: claude-setup's
# .claude/mcp.json applied to Claude Code's user scope at every login (#663).
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  system = nixos.evalSystem {modules = [./mcp-user-scope.nix];};
  cfg = system.config;
  svc = cfg.systemd.user.services.claude-mcp-user-scope;
  tool = nixos.lib.findFirst (p: (p.name or "") == "claude-mcp-user-scope") null cfg.environment.systemPackages;
in
  assay.suite "claude-mcp-user-scope" {
    # A oneshot of the user manager at login, skipped for users without the harness.
    oneshotAtLogin = assay.eq [svc.serviceConfig.Type svc.wantedBy] ["oneshot" ["default.target"]];
    skippedWithoutTheHarness = assay.eq svc.unitConfig.ConditionPathExists ["|%h/.claude/mcp.json" "|%h/.dotfiles/.claude/mcp.json"];
    # The submodule's declaration is the fallback where ~/.claude is not the checkout (#758).
    fallsBackToTheSubmodule = assay.eq (nixos.lib.hasInfix ''[ -r "$src" ] || src="$HOME/.dotfiles/.claude/mcp.json"'' tool.text) true;
    # A changed declaration re-registers, with no login needed.
    rerunsOnChange = assay.eq cfg.systemd.user.paths.claude-mcp-user-scope.pathConfig.PathChanged ["%h/.claude/mcp.json" "%h/.dotfiles/.claude/mcp.json" "%h/.dotfiles/.claude-setup/.claude/mcp.json"];
    # The unit runs the same tool the operator can run by hand.
    toolInstalled = assay.eq (tool != null) true;
    runsTheInstalledTool = assay.eq svc.serviceConfig.ExecStart "${tool}/bin/claude-mcp-user-scope";
    # Retired servers are dropped once mcp.json stops declaring them (#662).
    dropsRetiredServers = assay.eq (nixos.lib.hasInfix "for name in lean-ctx roam-code; do" tool.text) true;
    # It registers at user scope, never local or project, and only through the CLI.
    registersAtUserScope = assay.eq (map (s: nixos.lib.hasInfix s tool.text) ["claude mcp add-json -s user" "claude mcp remove -s user"]) [true true];
  }
