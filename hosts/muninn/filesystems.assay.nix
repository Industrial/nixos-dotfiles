# Colocated suite for hosts/muninn/filesystems.nix.
#
# The module is deliberately empty: mimir's /data at /mnt/mimir comes from the nfs-client
# feature (configuration.nix), never a second declaration here. These claims catch one
# added by habit. Everything else muninn mounts comes from ./disko.nix.
let
  assay = import ../../common/assay/default.nix;
  nixos = import ../../common/assay/nixos.nix;
  cfg = nixos.eval {
    modules = [./filesystems.nix];
    settings.hostname = "muninn";
  };
  nfsMounts = builtins.filter (fs: builtins.elem fs.fsType ["nfs" "nfs4"]) (builtins.attrValues cfg.fileSystems);
in
  assay.suite "muninn-filesystems" {
    addsNoMounts = assay.eq (builtins.attrNames cfg.fileSystems) (builtins.attrNames nixos.baseline.fileSystems);
    noMimirMount = assay.eq (cfg.fileSystems ? "/mnt/mimir") false;
    noNfsMounts = assay.eq nfsMounts [];
    noNfsClientSupport = assay.eq (cfg.boot.supportedFilesystems.nfs4 or false) false;
    addsNoSwap = assay.eq cfg.swapDevices [];
  }
