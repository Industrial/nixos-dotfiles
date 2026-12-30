# Colocated suite for features/ai/vedit/default.nix
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  cfg = nixos.eval {modules = [./default.nix];};
  added = lib.subtractLists (nixos.packageNames nixos.baseline) (nixos.packageNames cfg);
  package = lib.findFirst (p: lib.getName p == "id_vedit") null cfg.environment.systemPackages;
in
  assay.suite "vedit-feature" {
    # Industrial/id_vedit (#1060) puts `vedit` on the system PATH, and nothing else.
    installsVedit = assay.eq (nixos.hasPackage cfg "id_vedit") true;
    theBinaryIsVedit = assay.eq package.meta.mainProgram "vedit";
    addsOnlyVedit = assay.eq added ["id_vedit"];
  }
