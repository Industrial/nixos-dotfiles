# Colocated suite for features/ai/vrun/default.nix
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  cfg = nixos.eval {modules = [./default.nix];};
  added = nixos.lib.subtractLists (nixos.packageNames nixos.baseline) (nixos.packageNames cfg);
  package = nixos.lib.findFirst (p: nixos.lib.getName p == "id_vrun") null cfg.environment.systemPackages;
in
  assay.suite "vrun-feature" {
    # The rewritten commands call `vrun` by name, from the system PATH.
    installsVrun = assay.eq (nixos.hasPackage cfg "id_vrun") true;
    theBinaryIsVrun = assay.eq package.meta.mainProgram "vrun";
    addsOnlyVrun = assay.eq added ["id_vrun"];
  }
