# Colocated suite for features/ai/vcheck/default.nix
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  cfg = nixos.eval {modules = [./default.nix];};
  added = lib.subtractLists (nixos.packageNames nixos.baseline) (nixos.packageNames cfg);
  package = lib.findFirst (p: lib.getName p == "id_vcheck") null cfg.environment.systemPackages;
in
  assay.suite "vcheck-feature" {
    # Industrial/id_vcheck (#1064) puts `vcheck` on the system PATH, and nothing else.
    installsVcheck = assay.eq (nixos.hasPackage cfg "id_vcheck") true;
    theBinaryIsVcheck = assay.eq package.meta.mainProgram "vcheck";
    addsOnlyVcheck = assay.eq added ["id_vcheck"];
  }
