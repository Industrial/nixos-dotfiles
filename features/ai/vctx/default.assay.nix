# Colocated suite for features/ai/vctx/default.nix
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  cfg = nixos.eval {modules = [./default.nix];};
  added = nixos.lib.subtractLists (nixos.packageNames nixos.baseline) (nixos.packageNames cfg);
  vctx = lib.findFirst (p: lib.getName p == "id_vctx") null cfg.environment.systemPackages;
in
  assay.suite "vctx-feature" {
    # The MCP server mcp.json declares as `vctx` (`vctx mcp`) is on the system PATH:
    # Industrial/id_vctx (#1032), whose binary is still `vctx`.
    installsVctx = assay.eq (nixos.hasPackage cfg "id_vctx") true;
    theBinaryIsVctx = assay.eq vctx.meta.mainProgram "vctx";
    addsOnlyVctx = assay.eq added ["id_vctx"];

    # This repository's .vctxignore keeps the game's generated data out of search, glob and
    # the code index, and names a directory that exists (moved from the crate's suite).
    ignoresGeneratedGameData = let
      dir = "features/games/wow-forever/WTF/";
      rules = lib.splitString "\n" (builtins.readFile ../../../.vctxignore);
    in
      assay.eq [(builtins.elem dir rules) (builtins.pathExists (../../.. + "/${dir}"))] [true true];
  }
