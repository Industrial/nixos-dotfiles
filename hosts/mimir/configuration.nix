# Mimir system configuration (file server)
{
  inputs,
  lib,
  pkgs,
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
  # `fleet rollback mimir` (vswitch, #256).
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
  # SMART self-tests and drive temperatures (2027-01-02: no self-test had ever run). One new
  # root unit (smartd) and the drivetemp module; restarts nothing. The RAID5 members get
  # their ~28 h long tests a week apart. Rollback: delete these lines.
  features.monitoring.smartd.enable = true;
  features.monitoring.smartd.longTestDevices = map (serial: "/dev/disk/by-id/ata-ST20000NT001-3MB101_${serial}") [
    "ZYD2TC8D"
    "ZYD23HY1"
    "ZYD2QSQJ"
    "ZYD21RT3"
  ];
  features.nixos.graphics.amd.enable = true;
  # powersave + EPP balance_performance, not the fleet's `performance`
  # (features/performance/hardware): mimir is a mini NAS with a laptop CPU (5825U) beside
  # its drive bays. On `performance` it held 3.3–4.2 GHz at ~10% load and Tctl sat at
  # 95–97 °C, its limit, with the HDDs at 44–47 °C (2027-01-02). The driver is amd-pstate-epp
  # in active mode, which offers only `performance` and `powersave` (#1111 asked for
  # schedutil; cpupower refused it and the governor stayed). In active mode `powersave` still
  # boosts on demand; the energy-performance preference decides how eagerly, and
  # balance_performance keeps the traders' bursts fast. The EPP can only be written once the
  # governor is powersave, hence the unit after cpufreq.service. The switch reruns both.
  # Rollback: delete these lines.
  powerManagement.cpuFreqGovernor = lib.mkForce "powersave";
  systemd.services.cpufreq-epp = {
    description = "CPU energy-performance preference: balance_performance";
    after = ["cpufreq.service"];
    requires = ["cpufreq.service"];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.bash}/bin/bash -c 'for f in /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference; do echo balance_performance > \"$f\"; done'";
    };
  };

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

  # The agent stack, as on drakkar and muninn (ADR-0009, #353, #402). mimir is the trading
  # host: the `trader` user services run as tom in user@1000 and must keep their CPU and RAM,
  # so the agents get fixed, small caps. mimir has 64 GB, ~52 GB available on 2026-12-28 with
  # the traders running, and 16 threads. Two slots of 4 GiB and 4 vCPU (unit caps 5 GiB and
  # 400 % each) take at most 10 GiB and half the threads; a slot holds ~4.3 GiB of host RAM
  # while it runs (#649), so two at once leave ~43 GB. Slots start only on `vagent run`, and a
  # switch never restarts a running one. The way back to a host session is plain `claude`.
  # Rollback: `features.ai.agent-vm.enable = lib.mkForce false;`.
  # (Dotted, not an attribute set: bin/ci/feature-reachability reads `….enable = true`.)
  features.ai.agent-vm.enable = true;
  features.ai.agent-vm.operators = ["tom"];
  features.ai.agent-vm.slots = 2;
  features.ai.agent-vm.memory = 4096;
  features.ai.agent-vm.vcpu = 4;
  # The taps stay out of NetworkManager by a udev rule, not NetworkManager's unmanaged list: a
  # change to that list restarts NetworkManager on the switch, and NetworkManager runs eno1,
  # the traders' uplink (not restarted since boot). Rollback: delete this line.
  features.virtualisation.microvm-host.tapsUnmanagedBy = "udev";
  # Guests get a per-session bearer from vgateway, which uses tom's live login (as on drakkar).
  # tom logs in on mimir once with `claude`. The gateway's bind of the login's directory is
  # optional (#1029), so slots boot without it; until the login exists the model calls fail
  # (the gateway answers 5xx). Rollback: `features.ai.agent-vm.gateway.enable = lib.mkForce false;`.
  features.ai.agent-vm.gateway.enable = true;
  features.ai.agent-vm.gateway.credentialUser = "tom";
  features.ai.agent-vm.gateway.credentialFile = "/home/tom/.claude/.credentials.json";
  # Claude Code on the host: `claude` for tom's login, and the credential guard in managed
  # settings for every session vpilot starts here. Rollback: delete this line.
  features.ai.claude-code.enable = true;
  # vpilot, the operator's session daemon, on the mesh (meshId in common/fleet.nix), so vatlas
  # and `vpilot --remote mimir` on drakkar see and steer mimir's sessions.
  # Rollback: delete this line (the mesh alone: drop mimir's meshId).
  features.ai.vpilot.enable = true;
  # Host sessions are vpilot's children: they run in agents.slice, capped at 8G together and
  # never swapping, so an agent's build OOMs inside the slice, never the traders beside it in
  # user@1000. Rollback: delete these two lines.
  features.ai.agents-slice.enable = true;
  features.ai.agents-slice.memoryMax = "8G";
  systemd.user.services.vpilot.serviceConfig.Slice = "agents.slice";
}
