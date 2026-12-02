# V-268153 (CAT II) — NixOS must notify designated personnel if baseline configurations are
# changed in an unauthorized manner.
#
# Default: vfim (#375, features/security/vfim). It keeps a signed baseline of /etc and /boot
# (the paths the fix text's aide.conf names), rechecks it every hour, and exports the result
# to node_exporter; Prometheus' VfimBaselineChanged and VfimBaselineUntrusted alerts go
# through Alertmanager to the fleet's ntfy topic `fleet-alerts` (#672), which is where the
# designated personnel are notified. The store, which AIDE would also have hashed, is
# read-only and signature-checked (V-268154) and is verified by vverify.
#
# The check text asks `systemctl is-active aide.service` and accepts "configured to alert on
# file system changes". The equivalent here is `systemctl is-active vfim.service` with the
# alert rules loaded; docs/security/stig-triage.md records the deviation from the named tool.
#
# Why not the fix text's AIDE: it mails reports from a weekly root cron through /bin/mail,
# which does not exist on NixOS, to `root@notareal.email`, a placeholder that discards every
# report; the fleet runs no mail transport. And comin/vdeploy's whole job is applying
# baseline changes, so a monitor that knows nothing of system generations flags every
# deploy: vfim takes a new baseline when /run/current-system moves.
#
# Rollback, the one option kept: AIDE, as the fix text has it but run by a systemd unit and
# mailed through sendmail, when the host switches vfim off and supplies an address:
#
#   features.security.vfim.enable = lib.mkForce false;
#   security.stig.aideMailTo = "security@example.com";
#
# `full` and `test-host` profiles.
{
  config,
  lib,
  pkgs,
  ...
}: let
  # Where lib/features.nix wraps this module (every host), vfim has a switch and this
  # control turns it on by default; imported plainly (the STIG VM tests), vfim is simply on.
  vfim = config.features.security.vfim.enable or true;
  aide = !vfim;
  mailTo = config.security.stig.aideMailTo;
in {
  # A dependency feature on a host (switched on with mkDefault, so a host can force it
  # off), a plain module elsewhere.
  imports = [../../vfim];

  assertions = [
    {
      assertion = vfim || mailTo != null;
      message = ''
        V-268153 is rolled back to AIDE here (features.security.vfim.enable is false), and
        AIDE mails its integrity reports to designated personnel: there is no safe default
        for that address — the fix text's own example is "root@notareal.email", which would
        discard every report.

          security.stig.aideMailTo = "security@example.com";

        or keep vfim (the default), whose alerts go through Alertmanager to ntfy.
      '';
    }
  ];

  environment.systemPackages = lib.optional aide pkgs.aide;

  environment.etc = lib.optionalAttrs aide {
    "aide.conf" = {
      mode = "0444";
      text = ''
        database_in=file:/var/lib/aide/aide.db
        database_out=file:/var/lib/aide/aide.db.new
        gzip_dbout=yes

        # Report only; the notification is the systemd unit's job.
        report_url=stdout

        # What "baseline configuration" means on NixOS: /etc is generated from the closure, and
        # the closure itself is immutable, so watching /etc and the bootloader is what detects
        # an out-of-band change.
        Full = p+i+n+u+g+s+m+c+md5+sha256
        Config = p+i+u+g+sha256

        /etc    Config
        /boot   Full
        !/etc/mtab
        !/etc/machine-id
        !/var/lib/aide
      '';
    };
  };

  # optionalAttrs rather than mkIf, for the same reason as V-268108: mkIf wraps the unit in a
  # deferred node the colocated suite cannot read through, and the condition covers the whole
  # unit anyway.
  systemd.services = lib.optionalAttrs (aide && mailTo != null) {
    stig-aide-check = {
      description = "AIDE baseline integrity check (STIG V-268153, the rollback from vfim)";
      startAt = "Sun 00:00";
      serviceConfig.Type = "oneshot";
      path = [pkgs.aide pkgs.system-sendmail];
      script = ''
        mkdir -p /var/lib/aide
        if [ ! -f /var/lib/aide/aide.db ]; then
          # First run, or the first after an activation changed the baseline. Initialise
          # instead of reporting every file as new.
          aide -c /etc/aide.conf --init
          mv /var/lib/aide/aide.db.new /var/lib/aide/aide.db
          exit 0
        fi
        if ! aide -c /etc/aide.conf --check > /tmp/aide-report 2>&1; then
          sendmail -t <<EOF
        To: ${toString mailTo}
        Subject: AIDE integrity check findings on $(hostname)
        $(cat /tmp/aide-report)
        EOF
        fi
      '';
    };
  };
}
