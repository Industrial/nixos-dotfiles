# Colocated suite for features/ai/vctx/default.nix
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  cfg = nixos.eval {modules = [./default.nix];};
  added = nixos.lib.subtractLists (nixos.packageNames nixos.baseline) (nixos.packageNames cfg);
in
  assay.suite "vctx-feature" {
    # The MCP server mcp.json declares as `vctx` (`vctx mcp`) is on the system PATH.
    installsVctx = assay.eq (nixos.hasPackage cfg "vctx") true;
    addsOnlyVctx = assay.eq added ["vctx"];
  }
