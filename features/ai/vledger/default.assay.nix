# Colocated suite for features/ai/vledger/default.nix
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  cfg = nixos.eval {modules = [./default.nix];};
  added = lib.subtractLists (nixos.packageNames nixos.baseline) (nixos.packageNames cfg);
  package = lib.findFirst (p: lib.getName p == "id_vledger") null cfg.environment.systemPackages;
in
  assay.suite "vledger-feature" {
    # Industrial/id_vledger (#1059) puts `vledger` on the system PATH, and nothing else.
    installsVledger = assay.eq (nixos.hasPackage cfg "id_vledger") true;
    theBinaryIsVledger = assay.eq package.meta.mainProgram "vledger";
    addsOnlyVledger = assay.eq added ["id_vledger"];
  }
