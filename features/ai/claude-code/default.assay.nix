# Colocated suite for features/ai/claude-code/default.nix: the CLI and the tools its
# hooks shell out to, plus the MCP features it imports that make `claude-code`
# self-sufficient (the servers .claude/mcp.json declares).
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  system = nixos.evalSystem {modules = [./default.nix];};
  cfg = system.config;
  inherit (system) pkgs;
  installed = map (p: p.outPath) cfg.environment.systemPackages;
  installs = p: builtins.elem p.outPath installed;
  rootServers = (builtins.fromJSON (builtins.readFile ./../../../.mcp.json)).mcpServers;
in
  assay.suite "claude-code" {
    installsClaudeCode = assay.eq (installs pkgs.claude-code) true;

    # id-workflow hooks and the statusline shell out to these.
    installsHookTools = assay.eq (builtins.all installs [pkgs.bash pkgs.git pkgs.jq]) true;

    # uvx-launched MCP servers need a system python, or uv downloads a generic-linux
    # CPython that NixOS cannot exec (stub-ld, exit 127).
    installsSystemPython = assay.eq (installs pkgs.python3) true;

    # The Bash sandbox runtime (claude-setup #6): bubblewrap for the namespaces, socat for the
    # bridge to the network proxy.
    installsSandboxRuntime = assay.eq (builtins.all installs [pkgs.bubblewrap pkgs.socat]) true;

    # The root .mcp.json starts Nix-installed servers, and only an exact pin may use a package
    # runner: no @latest, no unversioned npx/bunx/uvx package (claude-setup #7).
    installsRootMcpServers = assay.eq (builtins.all installs [pkgs.mcp-server-fetch pkgs.mcp-server-git pkgs.mcp-server-time]) true;
    rootMcpServersArePinned = let
      servers = builtins.attrValues rootServers;
      runners = ["npx" "bunx" "uvx" "pnpm" "pipx"];
      args = s: s.args or [];
      exact = a: builtins.match "(@?[^@]+@[0-9]+\\.[0-9]+\\.[0-9]+([-+][0-9A-Za-z.-]+)?)|(.+==[0-9]+(\\.[0-9]+)+)" a != null;
      pinned = s: !(builtins.elem s.command runners) || builtins.any exact (args s);
      noLatest = s: !(builtins.any (a: builtins.match ".*@latest" a != null) (args s));
    in
      assay.eq (builtins.all (s: pinned s && noLatest s) servers) true;

    # Every MCP server .claude/mcp.json declares comes in through the imported features,
    # so enabling claude-code alone is enough for the harness to work.
    importsContext7 = assay.eq (nixos.hasPackage cfg "context7-mcp") true;
    # lean-ctx is retired (#662): claude-code no longer brings it or its login unit;
    # features.ai.lean-ctx is the way back.
    noLeanCtx = assay.eq (nixos.hasPackage cfg "lean-ctx") false;
    noLeanCtxHookPin = assay.eq (cfg.systemd.user.services ? lean-ctx-hook-binary) false;
    rootMcpHasNoLeanCtx = assay.eq (rootServers ? lean-ctx) false;
    importsMaestro = assay.eq (nixos.hasPackage cfg "maestro") true;
    importsMcpSearxng = assay.eq (nixos.hasPackage cfg "mcp-searxng") true;
    # roam-code is retired (#661): claude-code no longer brings it; features.ai.roam-code is the way back.
    noRoamCode = assay.eq (nixos.hasPackage cfg "roam-code") false;
    importsVctx = assay.eq (nixos.hasPackage cfg "id_vctx") true;
    # claude-setup's Bash hook runs vrun from PATH (#946).
    importsVrun = assay.eq (nixos.hasPackage cfg "id_vrun") true;
    rootMcpHasNoRoam = assay.eq (rootServers ? roam-code) false;

    # .claude/mcp.json is applied to the user scope at every login (#663; mcp-user-scope.assay.nix).
    importsMcpUserScope = assay.eq (cfg.systemd.user.services ? claude-mcp-user-scope) true;
  }
