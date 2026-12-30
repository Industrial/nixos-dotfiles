# Colocated suite for features/ai/vdocs/default.nix
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  cfg = nixos.eval {modules = [./default.nix];};
  added = lib.subtractLists (nixos.packageNames nixos.baseline) (nixos.packageNames cfg);
  package = lib.findFirst (p: lib.getName p == "id_vdocs") null cfg.environment.systemPackages;
in
  assay.suite "vdocs-feature" {
    # Industrial/id_vdocs (#1066) puts `vdocs` on the system PATH, and nothing else.
    installsVdocs = assay.eq (nixos.hasPackage cfg "id_vdocs") true;
    theBinaryIsVdocs = assay.eq package.meta.mainProgram "vdocs";
    addsOnlyVdocs = assay.eq added ["id_vdocs"];
  }
