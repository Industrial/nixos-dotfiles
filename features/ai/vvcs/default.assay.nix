# Colocated suite for features/ai/vvcs/default.nix
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  cfg = nixos.eval {modules = [./default.nix];};
  added = lib.subtractLists (nixos.packageNames nixos.baseline) (nixos.packageNames cfg);
  package = lib.findFirst (p: lib.getName p == "id_vvcs") null cfg.environment.systemPackages;
in
  assay.suite "vvcs-feature" {
    # Industrial/id_vvcs (#1069) puts `vvcs` on the system PATH, and nothing else.
    installsVvcs = assay.eq (nixos.hasPackage cfg "id_vvcs") true;
    theBinaryIsVvcs = assay.eq package.meta.mainProgram "vvcs";
    addsOnlyVvcs = assay.eq added ["id_vvcs"];
  }
