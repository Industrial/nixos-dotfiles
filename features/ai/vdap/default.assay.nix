# Colocated suite for features/ai/vdap/default.nix
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  cfg = nixos.eval {modules = [./default.nix];};
  added = lib.subtractLists (nixos.packageNames nixos.baseline) (nixos.packageNames cfg);
  package = lib.findFirst (p: lib.getName p == "id_vdap") null cfg.environment.systemPackages;
in
  assay.suite "vdap-feature" {
    # Industrial/id_vdap (#1070) puts `vdap` on the system PATH, and nothing else.
    installsVdap = assay.eq (nixos.hasPackage cfg "id_vdap") true;
    theBinaryIsVdap = assay.eq package.meta.mainProgram "vdap";
    addsOnlyVdap = assay.eq added ["id_vdap"];
  }
