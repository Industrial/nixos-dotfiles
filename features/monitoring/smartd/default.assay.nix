# Colocated suite for features/monitoring/smartd: SMART self-tests on a schedule, staggered
# long tests across a RAID's members, and drive temperatures in hwmon.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  eval = longTestDevices:
    nixos.eval {
      modules = [
        ./default.nix
        {features.monitoring.smartd = {inherit longTestDevices;};}
      ];
    };
  plain = eval [];
  raid = eval ["/dev/disk/by-id/a" "/dev/disk/by-id/b" "/dev/disk/by-id/c" "/dev/disk/by-id/d"];
  longDay = options: builtins.head (builtins.match ".*L/\\.\\./([0-9]+)/\\./04.*" options);
in
  assay.suite "smartd" {
    smartdOn = assay.eq plain.services.smartd.enable true;
    # node_exporter's hwmon collector reads drive temperatures only with drivetemp loaded.
    driveTemperaturesInHwmon = assay.eq (builtins.elem "drivetemp" plain.boot.kernelModules) true;
    # Every disk is found, listed or not; smartd skips one it already monitors.
    autodetectsTheRest = assay.eq [plain.services.smartd.autodetect raid.services.smartd.autodetect] [true true];
    weeklyShortTest = assay.eq (lib.hasInfix "S/../../7/03" plain.services.smartd.defaults.autodetected) true;
    neverWakesASleepingDisk = assay.eq (lib.hasInfix "-n standby,q" plain.services.smartd.defaults.autodetected) true;
    # A long test reads the whole disk (~28 h at 20 TB): one RAID member per week, never two.
    longTestsAWeekApart = assay.eq (map (d: longDay d.options) raid.services.smartd.devices) ["01" "08" "15" "22"];
    listedDevicesKeepTheirPaths = assay.eq (map (d: d.device) raid.services.smartd.devices) ["/dev/disk/by-id/a" "/dev/disk/by-id/b" "/dev/disk/by-id/c" "/dev/disk/by-id/d"];
  }
