# Assay: Linger, wrapped from the upstream prebuilt Linux release in an FHS env.
#
# Claims read the evaluated NixOS config: the package lands in systemPackages, the pinned
# release URL and hash move together with `version`, and the app runs inside buildFHSEnv
# (its runtime-extracted postgres/node/livekit need /lib64/ld-linux, so a plain patchelf
# wrap would start the shell and fail on first run).
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  cfg = nixos.eval {modules = [./default.nix];};
  pkg = lib.findFirst (p: lib.getName p == "linger") null cfg.environment.systemPackages;
  aarch64 = nixos.eval {modules = [./default.nix {nixpkgs.hostPlatform = "aarch64-linux";}];};
in
  assay.suite "linger" {
    installsLinger = assay.eq (nixos.hasPackage cfg "linger") true;
    pinsVersion = assay.eq pkg.version "0.1.14";
    sourceIsTheVersionedRelease =
      assay.eq pkg.src.url
      "https://github.com/simplexai-labs/linger/releases/download/desktop-v0.1.14/Linger-0.1.14-linux-x64.tar.gz";
    pinsReleaseHash = assay.eq pkg.src.outputHash "sha256-LnZwKcxuig/iDO0ILZn4yJUlobIQlwpnIReXkQZ3qFU=";
    runsInFhsEnv = assay.eq (pkg ? fhsenv) true;
    wrapsUnwrappedRelease = assay.eq pkg.unwrapped.pname "linger-unwrapped";
    metaPlatformsX86Only = assay.eq pkg.meta.platforms ["x86_64-linux"];
    notInstalledOffX86 = assay.eq (nixos.hasPackage aarch64 "linger") false;
  }
