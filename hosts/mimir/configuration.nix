# Mimir system configuration (file server)
{
  inputs,
  lib,
  ...
}: {
  imports = [
    inputs.disko.nixosModules.disko
    ./disko.nix
    ./filesystems.nix
    ./hardware.nix
  ];

  # profiles.ai.enable = true;
  profiles.base.enable = true;
  profiles.communication.enable = true;
  # profiles.creative.enable = true;
  profiles.desktop.enable = true;
  # Mimir is a headless-first file server; GNOME is the only desktop it needs. The desktop
  # profile turns Hyprland on fleet-wide, so opt out here rather than in the profile.
  features.window-manager.hyprland.enable = lib.mkForce false;
  profiles.development.enable = true;
  # profiles.gaming.enable = true;

  # vdeploy (Voltaic) deploys mimir (GH-160): the `vdeploy` role in common/fleet.nix
  # puts it in deploy mode; every switch is health-checked with vhealth and rolled back
  # when unhealthy. comin is gone (GH-225). It waits for main to go quiet first
  # (deployDebounce in common/fleet.nix), and fast-forwards ~/.dotfiles. Rollback:
  # `fleet deploy mimir --legacy` (deploy-rs).
  features.nix.vdeploy.enable = true;
  # sops-nix canary (#340): secrets/hosts/mimir.json decrypted at activation (setupSecrets)
  # with the ed25519 host key to /run/secrets/canary (tom, 0400). Read by nothing, restarts
  # nothing: no unit is added and none restarted. Rollback: delete this line.
  features.security.sops.canary.enable = true;
  # The operator's password from sops (#341, ADR-0013): operator-password-hash (shared.json)
  # becomes tom's hashedPasswordFile. mimir uses the perl user manager, so it applies when the
  # account is created; the current /etc/shadow hash stays. Rollback: delete this line.
  features.security.sops.operatorPassword.enable = true;
  # Store signing (#342, ADR-0007): every local build is signed with mimir-store-1
  # (nix-store-signing-key from secrets/hosts/mimir.json, root 0400), and paths signed by
  # any fleet storeKey are trusted. The operator stays trusted for now. Changes nix.conf, so
  # the switch restarts nix-daemon. Rollback: delete this line.
  features.hardening.storeSigning.enable = true;
  # The operator out of nix.settings.trusted-users (#342, ADR-0007): nothing pushes into
  # mimir but the legacy rollback, whose closures are signed by fleet keys (checkSigs).
  # Changes nix.conf, so the switch restarts nix-daemon.
  # Rollback: features.hardening.operatorTrusted = lib.mkForce true;
  features.hardening.operatorTrusted = false;
  # vhealth (GH-180): the probes vdeploy decides on (nix-daemon as the vhealth user, sshd,
  # node_exporter, and whatever mimir's features declare).
  features.nix.vhealth.enable = true;
  features.fleet.nix-remote-builder-client.enable = true;
  # vbuild (Voltaic) as the build hook (#342): it builds on drakkar as tom whether or not
  # drakkar trusts tom (checks.vbuild-vm-untrusted); Nix's build-remote needs the trust.
  # Rollback: delete this line; Nix's default build hook comes back.
  features.fleet.vbuild.enable = true;
  features.fleet.remote-access.enable = true;
  # Post-quantum-only ssh: hybrid ML-KEM/sntrup kex, no RSA host key, ed25519 user keys (#350).
  features.network.ssh.modernOnly = true;
  features.fleet.remote-desktop-relay.enable = true;
  features.monitoring.grafana.enable = true;
  features.monitoring.homepage-dashboard.enable = true;
  features.monitoring.prometheus-exporter.enable = true;
  features.monitoring.prometheus.enable = true;
  # Alert delivery (#672): Alertmanager and ntfy on the tailnet address; mimir is
  # common/fleet.nix `alertingHost`. Rollback: delete this line.
  features.monitoring.alerting.enable = true;
  # vposture (#347, #351), last after muninn and drakkar: one new read-only unit and its
  # user. Rollback: delete this line.
  features.monitoring.vposture.enable = true;
  # vleak (#367), last after muninn and drakkar: one new read-only unit (its own user, no
  # privilege, Nice 19, idle I/O, MemoryMax 1G) and its account. Rollback: delete this line.
  features.security.vleak.enable = true;
  features.nixos.graphics.amd.enable = true;

  # Anduril NixOS STIG V1R3, base-safe (68 controls). Mimir is the only host that
  # carries it: it is the file server, so it is the one machine where nobody is
  # typing at the console and the audit set costs nothing anybody feels. The
  # baseline used to be in profiles/base.nix and therefore on all four hosts —
  # ADR-0004 records why it is here instead, and profiles/base.nix keeps the
  # option surface so stigReport still evaluates for the other three.
  #
  # Two controls here need a REBOOT, not just a switch: V-268092 (audit=1) and
  # V-268093 (audit_backlog_limit=65536) add kernel command line parameters, and
  # `switch-to-configuration switch` cannot change a running kernel's cmdline.
  # The report renders them "Configured (pending reboot)" until mimir restarts.
  features.security.stig.profiles.base-safe.enable = true;

  features.storage.nfs-server.enable = true;

  # features.media.jellyfin.enable = true;
  # features.media.flexget.enable = true;
  # features.media.jackett.enable = true;
  # features.media.qbittorrent-nox.enable = true;
  # features.media.transmission.enable = true;
  # features.media.seerr.enable = true;
  # features.media.invidious.enable = true;

  # /etc is the upstream overlay, with the host's stateful files carried in and out (GH-185;
  # gate: etc-overlay-live-switch-mimir). The STIG audit rules reload on the switch, so their
  # /etc watches follow the mount. Rollback: lib.mkForce false copies the state back out.
  features.nixos.etc-overlay.enable = true;
}
