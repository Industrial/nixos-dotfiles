# Colocated suite for features/ai/vtest/default.nix
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  cfg = nixos.eval {modules = [./default.nix];};
  added = lib.subtractLists (nixos.packageNames nixos.baseline) (nixos.packageNames cfg);
  package = lib.findFirst (p: lib.getName p == "id_vtest") null cfg.environment.systemPackages;
in
  assay.suite "vtest-feature" {
    # Industrial/id_vtest (#1065) puts `vtest` on the system PATH, and nothing else.
    installsVtest = assay.eq (nixos.hasPackage cfg "id_vtest") true;
    theBinaryIsVtest = assay.eq package.meta.mainProgram "vtest";
    addsOnlyVtest = assay.eq added ["id_vtest"];
  }
