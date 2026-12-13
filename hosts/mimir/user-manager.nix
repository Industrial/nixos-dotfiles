# The operator's systemd user manager starts after /data has been tried, not before.
#
# tom lingers on mimir, so user@1000.service starts at boot and loads tom's user units then.
# The trader units (Code/rust/nautilus-trader/deploy/systemd, installed with `systemctl --user
# link`) are symlinks into /data, and the paper units log and run from paths under it. /data is
# `nofail` (./filesystems.nix), so local-fs.target does not wait for it and nothing else did
# either: on 2026-12-11, after a power cut, user@1000 started at 02:34:43.36 and /data was
# mounted at 02:34:45.86. Every unit linked into /data loaded as not-found, and systemd never
# looks again without a daemon-reload; the paper units failed 209/STDOUT on their log file.
#
# The fix is ordering only: After=data.mount, and no Wants=, Requires= or RequiresMountsFor=.
#   - At boot, local-fs.target already wants data.mount, so its job is in the boot
#     transaction and user@1000's start job waits for it to finish, successfully or not.
#   - A /data that fails (a dead member: RAID5 will not mount degraded, the label's device
#     never becomes ready and its job times out after DefaultDeviceTimeoutSec, 90 s) still
#     ends that job, and user@1000 then starts. tom's units for /data fail visibly, and the
#     host stays reachable with tom able to log in: checks.mimir-user-manager-after-data.
#   - With no data.mount job queued (any later start of user@1000), After= orders nothing,
#     so a failed array is not retried, and waited on, at each login.
# The cost: a login by tom while data.mount is still running waits for it (logind's session
# waits for user@1000's start job). Other users are unaffected.
#
# Rejected: installing the units as real files under ~/.config (they would load, but their
# ExecStart, WorkingDirectory and logs are still on /data, and a user unit cannot order after
# the system's data.mount, so each would need its own mount check and retry); and a system
# oneshot after data.mount that runs `systemctl --user daemon-reload` and restarts the user
# targets (it patches over the race after the fact, and reloads the live trader's manager).
#
# Two settings keep a deploy from touching the running user manager, and with it the live
# trader (switch-to-configuration-ng, parse_unit and the template-instance branch):
#   - X-RestartIfChanged=false: the switch that adds this drop-in changes user@1000's unit,
#     and without it the switch would restart the manager. user@.service.d already carries it
#     (nixos/modules/system/boot/systemd/user.nix); set here too so it holds on its own.
#   - X-StopOnRemoval=false: when an instance's drop-ins go away (this module turned off, a
#     revert, a vdeploy rollback to a generation before it), the switch STOPS the instance
#     unless the old drop-in says otherwise. Both directions are switched live in the test.
#
# uid 1000 is pinned for tom, not allocated (features/nixos/users: NFS authorises by number).
#
# Rollback: mimir.userManagerAfterData = false; in ./configuration.nix (the switch leaves the
# running manager alone, as above).
{
  config,
  lib,
  ...
}: {
  options.mimir.userManagerAfterData = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Order the operator's user manager (user@1000.service) after data.mount.";
  };

  config = lib.mkIf config.mimir.userManagerAfterData {
    systemd.services."user@1000" = {
      # Only the template user@.service exists upstream; the default (asDropinIfExists) would
      # write user@1000.service as a whole unit holding nothing but this.
      overrideStrategy = "asDropin";
      after = ["data.mount"];
      restartIfChanged = false;
      unitConfig."X-StopOnRemoval" = false;
    };
  };
}
