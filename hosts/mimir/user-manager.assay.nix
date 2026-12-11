# Colocated suite for hosts/mimir/user-manager.nix: the drop-in that orders tom's user manager
# after /data. Claims read the unit text NixOS generates, since what matters is what systemd and
# switch-to-configuration read, not the attribute set. The behaviour (a boot with /data failed,
# a boot with it mounted, and switching the drop-in in and out under a running user unit) is
# checks.mimir-user-manager-after-data (./user-manager-test.nix).
let
  assay = import ../../common/assay/default.nix;
  nixos = import ../../common/assay/nixos.nix;
  inherit (nixos) lib;

  eval = extra:
    nixos.eval {
      modules = [./filesystems.nix ./user-manager.nix] ++ extra;
      settings.hostname = "mimir";
    };
  cfg = eval [];
  off = eval [{mimir.userManagerAfterData = false;}];

  unit = cfg.systemd.units."user@1000.service";
  lines = lib.splitString "\n" unit.text;
  has = line: builtins.elem line lines;
in
  assay.suite "mimir-user-manager" {
    onByDefault = assay.eq cfg.mimir.userManagerAfterData true;
    # A drop-in (user@1000.service.d/overrides.conf), never a whole user@1000.service.
    isDropin = assay.eq unit.overrideStrategy "asDropin";
    orderedAfterData = assay.eq (has "After=data.mount") true;
    # Ordering only: a failed /data must not fail or block the operator's manager.
    noRequirement = assay.eq (lib.any (l: lib.hasPrefix "Requires" l || lib.hasPrefix "Wants=" l || lib.hasPrefix "BindsTo=" l) lines) false;
    # A deploy never restarts the manager (and the live trader under it) ...
    notRestartedOnChange = assay.eq (has "X-RestartIfChanged=false") true;
    # ... and removing the drop-in never stops it.
    notStoppedOnRemoval = assay.eq (has "X-StopOnRemoval=false") true;
    # /data stays nofail, and NFS stays gated on it: this module changes neither.
    dataStillNofail = assay.eq (builtins.elem "nofail" cfg.fileSystems."/data".options) true;
    nfsStillGated = assay.eq cfg.systemd.services.nfs-server.unitConfig.RequiresMountsFor "/data";
    offRemovesDropin = assay.eq (off.systemd.units ? "user@1000.service") false;
  }
