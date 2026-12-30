# Colocated suite for features/ai/vmem/default.nix
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  cfg = nixos.eval {modules = [./default.nix];};
  added = lib.subtractLists (nixos.packageNames nixos.baseline) (nixos.packageNames cfg);
  package = lib.findFirst (p: lib.getName p == "id_vmem") null cfg.environment.systemPackages;
in
  assay.suite "vmem-feature" {
    # Industrial/id_vmem (#1068) puts `vmem` on the system PATH, and nothing else.
    installsVmem = assay.eq (nixos.hasPackage cfg "id_vmem") true;
    theBinaryIsVmem = assay.eq package.meta.mainProgram "vmem";
    addsOnlyVmem = assay.eq added ["id_vmem"];
  }
