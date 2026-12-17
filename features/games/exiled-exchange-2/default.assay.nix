# Assay: Exiled Exchange 2, wrapped from the upstream AppImage.
#
# Claims read the evaluated NixOS config: the package in systemPackages and the pinned release
# it comes from, so a bump that moves `version` without the URL (or the reverse) fails here.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  cfg = nixos.eval {modules = [./default.nix];};
  pkg = lib.findFirst (p: lib.getName p == "exiled-exchange-2") null cfg.environment.systemPackages;
  aarch64 = nixos.eval {modules = [./default.nix {nixpkgs.hostPlatform = "aarch64-linux";}];};
in
  assay.suite "exiled-exchange-2" {
    installsExiledExchange2 = assay.eq (nixos.hasPackage cfg "exiled-exchange-2") true;
    pinsVersion = assay.eq pkg.version "1.0.101";
    sourceIsTheVersionedAppImage =
      assay.eq pkg.src.url
      "https://github.com/Kvan7/Exiled-Exchange-2/releases/download/v1.0.101/Exiled-Exchange-2-1.0.101.AppImage";
    pinsAppImageHash = assay.eq pkg.src.outputHash "sha256-E55gNhB69Vp+oIWrlt+FNuCt+fD/Nq+kW8o3s0Tv254=";
    wrapsAppImage = assay.eq (pkg ? fhsenv) true;
    metaPlatformsX86Only = assay.eq pkg.meta.platforms ["x86_64-linux"];
    notInstalledOffX86 = assay.eq (nixos.hasPackage aarch64 "exiled-exchange-2") false;
  }
