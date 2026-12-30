# Colocated suite for features/ai/vweb/default.nix
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  cfg = nixos.eval {modules = [./default.nix];};
  added = lib.subtractLists (nixos.packageNames nixos.baseline) (nixos.packageNames cfg);
  package = lib.findFirst (p: lib.getName p == "id_vweb") null cfg.environment.systemPackages;
in
  assay.suite "vweb-feature" {
    # Industrial/id_vweb (#1067) puts `vweb` on the system PATH, and nothing else.
    installsVweb = assay.eq (nixos.hasPackage cfg "id_vweb") true;
    theBinaryIsVweb = assay.eq package.meta.mainProgram "vweb";
    addsOnlyVweb = assay.eq added ["id_vweb"];
  }
