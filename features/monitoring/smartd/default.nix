# smartd: SMART monitoring and scheduled self-tests for a host's disks, and drive
# temperatures in hwmon (the `drivetemp` kernel module) so node_exporter's hwmon collector
# keeps them (node_hwmon_temp_celsius{chip=~"…ata…"}).
#
# Until 2027-01-02 no fleet host ran a SMART self-test, ever, and nothing kept drive
# temperatures. smartd logs attribute changes and failures to the journal and warns
# logged-in users (wall).
#
# Tests: a short self-test (~1-2 min) every Sunday at 03:00. A long self-test reads the
# whole disk (~28 h on a 20 TB drive), so with `longTestDevices` each listed disk gets its
# own day of the month (1st, 8th, 15th, 22nd, ...) at 04:00 and a RAID never has two members
# busy at once. Every other disk is autodetected (DEVICESCAN comes after the listed ones,
# and smartd skips a disk it already monitors) and has its long test on the 1st.
#
# Probe (no root): `systemctl status smartd`, `journalctl -u smartd`, and
# `grep -l drivetemp /sys/class/hwmon/hwmon*/name`.
# Off on one host: `features.monitoring.smartd.enable = lib.mkForce false;`.
{
  config,
  lib,
  ...
}: let
  cfg = config.features.monitoring.smartd;
  # -a: all attributes, health and error logs; -o on: automatic offline data collection;
  # -S on: attribute autosave; -n standby,q: never wake a sleeping disk to poll it;
  # -W 4,45,55: log a 4 C change, note 45 C, warn at 55 C.
  common = "-a -o on -S on -n standby,q -W 4,45,55";
  short = "S/../../7/03";
  schedule = day: "-s (${short}|L/../${day}/./04)";
  pad = n:
    if n < 10
    then "0${toString n}"
    else toString n;
in {
  options.features.monitoring.smartd.longTestDevices = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [];
    example = ["/dev/disk/by-id/ata-ST20000NT001-3MB101_ZYD2TC8D"];
    description = ''
      Disks (stable /dev/disk/by-id paths) that each get their own day of the month for
      the long self-test: the first on the 1st, the next on the 8th, and so on, a week
      apart. Empty: smartd autodetects every disk and tests them all on the 1st.
    '';
  };

  config = {
    boot.kernelModules = ["drivetemp"];

    services.smartd = {
      enable = true;
      autodetect = true;
      defaults.autodetected = "${common} ${schedule "01"}";
      devices =
        lib.imap0 (i: device: {
          inherit device;
          options = "${common} ${schedule (pad (1 + lib.mod (7 * i) 28))}";
        })
        cfg.longTestDevices;
      notifications.wall.enable = true;
    };
  };
}
