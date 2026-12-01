# STIG test-host profile — the whole benchmark accounted for on one real machine.
#
# Enabled by hosts/muninn/configuration.nix, and by that host only (ADR-0008). muninn is the
# fleet's STIG test host: every one of the 103 controls is either configured here, covered by
# external evidence (profiles/external-evidence.nix), or excluded below with a written reason.
# Nothing is left "Not Implemented".
#
# It differs from profiles/full.nix in one way that matters. `full` configures everything and
# is for VM targets, where a control that locks the machine out is a test result. This profile
# runs on a laptop with an operator, a deployer and one network uplink, so the controls that
# would cut any of those off are excluded, and each exclusion says what would have to be true
# for the control to be applied.
#
# Composition: base-safe's 68 controls by import, never by a second copy of its list, plus the
# 16 below. `implemented` is a list, so the two profiles' contributions concatenate.
{lib, ...}: let
  baseSafeProfile = ./base-safe.nix;

  # Controls from the `full` set that this host carries on top of base-safe.
  testHostModules = [
    # Consent banners — ../lib/dow-banner.nix holds the text once for all three.
    ../controls/V-268082.nix # console / CLI
    ../controls/V-268083.nix # SSH
    ../controls/V-268084.nix # graphical greeter

    # Logon controls.
    #
    # V-268081 locks an account after three failed logons and does not unlock it by itself.
    # On this host that reaches the console, the GDM greeter and the lock screen (gdm-password
    # is `auth substack login`). It does not reach SSH: sshd here takes keys only, a key
    # logon never runs the auth stack, and the operator's sudo rule needs no password. So a
    # locked operator comes back in over SSH and runs `sudo faillock --user <name> --reset`;
    # failing that, a reboot clears the tally (/run/faillock). Proven on this host's own
    # configuration by ../tests/test-host-logon.nix.
    ../controls/V-268081.nix # three-strike lockout, released by an administrator
    ../controls/V-268086.nix # 10-minute idle lock
    ../controls/V-268172.nix # no console autologin (CAT I, assertion)
    ../controls/V-268174.nix # disable accounts after 35 days idle

    # Audit notification.
    ../controls/V-268101.nix # notify at 75% volume
    ../controls/V-268102.nix # notify at 90% volume

    # Password policy beyond complexity. V-268170 is what makes pwquality.conf (base-safe's
    # six settings and minlen below) apply when a user changes a password. V-268132
    # (PASS_MIN_DAYS 1) is excluded below, not carried: nothing enforces it.
    ../controls/V-268133.nix # PASS_MAX_DAYS 180
    ../controls/V-268134.nix # minlen 15
    ../controls/V-268170.nix # pam_pwquality ahead of pam_unix in passwd, chpasswd, sudo

    # Accounts and privilege.
    ../controls/V-268135.nix # unique interactive UIDs (assertion)
    ../controls/V-268136.nix # PKCS#11 token support (package only)
    ../controls/V-268152.nix # nix daemon limited to root + wheel
    ../controls/V-268155.nix # no sudo credential cache
  ];

  idOf = path: builtins.head (builtins.match "(V-[0-9]+)\\.nix" (builtins.baseNameOf (toString path)));
in {
  imports = [baseSafeProfile] ++ testHostModules;

  security.stig = {
    # mkForce because base-safe, which this profile imports, labels itself "base-safe". The
    # report reads this label to say which baseline a host carries.
    profile = lib.mkForce "test-host";

    # base-safe's 68 plus these 16. Derived from the import list, never hand-listed.
    implemented = map idOf testHostModules;

    # `requiresReboot` and `deferredVerification` come from base-safe unchanged. None of the 16
    # controls above is a kernel parameter or runtime-only state, and an excluded control has
    # nothing to defer.

    # Not applied on this host, each with the reason. The first three are the benchmark's
    # procedural controls and are excluded wherever the benchmark is carried. The other
    # fourteen are decisions about this machine, each carrying the owner's ruling (2026-11-29,
    # #349).
    #
    # One more, V-268132, is here under ADR-0008's decision 4: a control whose module is
    # present and not in effect is not reported as compliant, and a PAM line without a VM
    # test of what it enforces does not go into the login stacks of a real machine. That rule
    # kept V-268081 and V-268170 in this list until their modules were reworked.
    exclude =
      import ../lib/procedural-exclusions.nix
      // {
        # --- radios ---
        "V-268146" = "Not applied (CAT I). The published fix is networking.wireless.enable = false, which removes wpa_supplicant. On this host that option evaluates true because NetworkManager uses wpa_supplicant as its WiFi backend, so the fix turns WiFi off. WiFi is this laptop's only uplink: with it off the host drops off the network and out of reach of its deployer.";
        "V-268147" = "Not applied, by the owner's ruling (2026-11-29, #349). The fix is hardware.bluetooth.enable = false. Bluetooth is enabled on this host deliberately (hosts/muninn/hardware.nix and features/nixos/bluetooth) for the operator's peripherals, and applying the control removes them.";

        # --- cryptography and time ---
        "V-268168" = "Not applied (CAT I). NixOS ships no FIPS-validated cryptographic module, so fips=1 on the kernel command line would assert a validation that does not exist, and the requirement would still not be met. In FIPS mode the kernel also rejects non-approved algorithms, which risks a host that cannot unlock its LUKS root (V-268144). To be revisited with VM evidence that a LUKS-rooted NixOS boots with fips=1.";
        "V-268149" = "Not applied. The fix pins tick.usnogps.navy.mil and tock.usnogps.navy.mil as the only time servers; they are DoD servers and this host is not on a DoD network, so the change would replace working time servers with unreachable ones. Time synchronisation itself is on (V-268151) with the poll interval the benchmark requires (V-268150).";

        # --- audit off-load ---
        "V-268108" = "Not applied until a fleet log collector exists; then applied, by the owner's ruling (2026-11-29, #349). The fleet has no remote log collector, so there is no endpoint to off-load audit records to (security.stig.remoteLogging.url has no default by design). Records stay on this host, on its LUKS-encrypted disk, under the storage thresholds and actions of V-268103, V-268104, V-268105 and V-268106.";
        "V-268109" = "Not applied until a fleet log collector exists, together with V-268108 (owner's ruling 2026-11-29, #349). There is no remote log server to authenticate, because audit records are not off-loaded (see V-268108). Becomes applicable together with V-268108 once a collector exists.";

        # --- PKI, directory and multifactor ---
        "V-268124" = "Not applied. The control needs a PKI trust anchor and an SSSD configuration that consumes it (security.stig.pkiCaBundle, security.stig.sssdConfig). The fleet has no directory service and no DoD PKI; the single operator account is local and no certificate authentication is in use.";
        "V-268178" = "Not applied. The requirement expires authenticators cached by SSSD after one day. This host runs no SSSD and has no network identity provider, so there are no cached authenticators; the single operator account is local.";
        "V-268177" = "Not applied. The fix is security.pam.p11.enable = true, which authenticates against a certificate on a PKCS#11 token. No such token is issued to the operator and the fleet has no PKI to issue one (V-268124), so enabling pam_p11 would add a module to the login stacks with nothing to verify.";
        "V-268179" = "Not applied. The control caches certificate revocation data for PKI authentication through pam_p11. With no PKI authentication on this host (V-268124, V-268177) there are no certificates to validate and no revocation data to cache.";

        # --- a module that renders and does not enforce (decision 4) ---
        "V-268132" = "Not applied: nothing on this system enforces a minimum password age, so carrying the control would report one that does not exist. The fix writes PASS_MIN_DAYS 1 to /etc/login.defs and the published check, a grep of that file, passes. shadow 4.20.3 no longer implements the setting: useradd leaves the minimum-age field of a new account empty, chage has no --mindays and passwd no -n, and NixOS has no option that sets the field for a declared user. Written into /etc/shadow by hand the field is honoured by pam_unix, which keeps the old password and says 'You must wait longer to change your password', but passwd then prints 'password updated successfully' and exits 0, because pam_unix is 'sufficient' in the password stack nixpkgs renders. The VM test stig-V-268132 pins each of these observations; the control returns when one of them changes.";

        # --- integrity, devices, accounts, network ---
        "V-268153" = "Not applied until vfim (#375) and an alert route (#381) exist, by the owner's ruling (2026-11-29, #349). The control mails AIDE integrity reports to designated personnel, and this host has no mail transport and no address to deliver to (security.stig.aideMailTo has no default by design). Unauthorised change to the system closure is prevented by the read-only Nix store with signature checking (V-268154). features/nix/vverify checks the store against its database once a week on this host (#437) and exports the result as a metric, but it notifies nobody, so it does not meet the control either.";
        "V-268139" = "Not applied, by the owner's ruling (2026-11-29, #349). usbguard blocks every USB device that is not in its policy, and the policy has to be generated on the device with the operator's real peripherals attached (usbguard generate-policy). That is a root action at the laptop; until services.usbguard.rules holds that policy, enabling the service would block those peripherals.";
        "V-268138" = "Not applied, by the owner's decision (2026-12-01, #349), which replaces the ruling of 2026-11-29 to apply it once #340 and #341 landed. The fix is users.mutableUsers = false, which makes the declared hash authoritative: passwd stops working and the next activation undoes any change made with it. The precondition now holds (the operator's hash comes from sops, #341, ADR-0013), and the owner decided against applying it anyway. Users stay mutable here, so the operator's password is changed on the host with passwd and the sops hash applies only when the account is created (ADR-0013). Direct root logon, which the requirement names, is closed without it: root's password is locked by declaration and sshd refuses root (V-268137).";
        "V-268158" = "Not applied. The published rule refuses SSH traffic above 1 MB/s from a single source address. The fleet moves Nix store paths over SSH (nix copy on deploy, remote builds; this host runs the remote-builder server), so the limit would refuse the host's own deploy and build traffic.";
      };
  };
}
