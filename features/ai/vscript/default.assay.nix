# Colocated suite for features/ai/vscript/default.nix
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  cfg = nixos.eval {modules = [./default.nix];};
  added = lib.subtractLists (nixos.packageNames nixos.baseline) (nixos.packageNames cfg);
  package = lib.findFirst (p: lib.getName p == "id_vscript") null cfg.environment.systemPackages;
in
  assay.suite "vscript-feature" {
    # Industrial/id_vscript (#1061) puts `vscript` on the system PATH, and nothing else.
    installsVscript = assay.eq (nixos.hasPackage cfg "id_vscript") true;
    theBinaryIsVscript = assay.eq package.meta.mainProgram "vscript";
    addsOnlyVscript = assay.eq added ["id_vscript"];
  }
