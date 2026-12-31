# Muninn system configuration (work laptop)
# Acts as monitoring standby when mimir is down.
# Mounts mimir's /data at /mnt/mimir like drakkar (features.storage.nfs-client; the
# "nfs-client" role in common/fleet.nix puts it in mimir's export list).
{inputs, ...}: {
  imports = [
    inputs.disko.nixosModules.disko
    ./disko.nix
    ./filesystems.nix
    ./hardware.nix
  ];

  profiles.ai.enable = true;
  # vbuild (Voltaic) replaces build-remote as the Nix build hook (#437, as drakkar GH-156).
  # muninn has no remote builders, so its visible effect is an immediate decline.
  # Rollback: delete this line; Nix's default build hook comes back.
  features.fleet.vbuild.enable = true;
  profiles.base.enable = true;
  profiles.communication.enable = true;
  # vfetch (Voltaic, #437, as drakkar GH-155): the concurrent closure fetcher, as a CLI, and
  # vfetch serve as the first substituter, so every substitution here fetches through it.
  # Rollback: delete these two lines, and Nix substitutes directly.
  features.cli.vfetch.enable = true;
  features.nix.vfetch.enable = true;
  # profiles.creative.enable = true;
  profiles.desktop.enable = true;
  # vverify (Voltaic, #437, as drakkar GH-158): the store checked against its database
  # weekly, into node_exporter. Rollback: delete this line.
  features.nix.vverify.enable = true;
  profiles.development.enable = true;
  # profiles.gaming.enable = true;
  # vgen (Voltaic, #437, as drakkar GH-190) owns generation retention and the boot entries;
  # vgc only collects. Rollback: delete this line, and vgc prunes with nix-env again.
  features.nixos.vgen.enable = true;

  # vdeploy (Voltaic) deploys muninn (#437): the `vdeploy` role in common/fleet.nix puts it
  # in deploy mode; every switch is health-checked with vhealth and rolled back when
  # unhealthy. comin is gone. Rollback: `fleet rollback muninn` (vswitch, #256).
  features.nix.vdeploy.enable = true;
  # claude-setup (#758): vdeploy keeps the .claude-setup submodule at the commit main pins, so
  # agent sessions here get its mcp.json servers (claude-mcp-user-scope) and the harness is
  # on disk. drakkar does not name it: its live checkout is rolled out by hand. The credential
  # guard does not depend on this; it is in managed settings on every claude-code host.
  # Rollback: delete this line.
  features.nix.vdeploy.dotfiles.submodules = [".claude-setup"];
  features.fleet.nix-remote-builder-server.enable = true;
  features.fleet.remote-access.enable = true;
  # Post-quantum-only ssh: hybrid ML-KEM/sntrup kex, no RSA host key, ed25519 user keys (#350).
  features.network.ssh.modernOnly = true;
  # vfiles (Voltaic, #437, as drakkar GH-188): declared dotfiles placed by one linker, not
  # one activation script per feature. Rollback: delete this line, and the scripts come back.
  features.nixos.vfiles.enable = true;
  features.monitoring.grafana.enable = true;
  features.monitoring.homepage-dashboard.enable = true;
  features.monitoring.prometheus-exporter.enable = true;
  # vhealth (Voltaic, #437): the probes muninn's features declare (nix-daemon as the vhealth
  # user, sshd, node_exporter, ...), checked every minute into node_exporter; `vhealth
  # check`. vdeploy's deploy mode decides keep or roll back with it. Rollback: delete this line.
  features.nix.vhealth.enable = true;
  # sops-nix canary (#340): secrets/hosts/muninn.json decrypted at activation with the ed25519
  # host key to /run/secrets/canary (tom, 0400). Read by nothing, restarts nothing; muninn is
  # first, then drakkar, then mimir. Rollback: delete this line.
  features.security.sops.canary.enable = true;
  # The operator's password from sops (#341, ADR-0013): operator-password-hash (shared.json)
  # becomes tom's hashedPasswordFile. muninn runs userborn (#437), so, as on drakkar, the sops
  # hash REPLACES the current password at the switch and at every activation after it; a
  # passwd here is undone by the next activation. Rollback: delete this line.
  features.security.sops.operatorPassword.enable = true;
  # Store signing (#342, ADR-0007): every local build is signed with muninn-store-1
  # (nix-store-signing-key from secrets/hosts/muninn.json, root 0400), and paths signed by
  # any fleet storeKey are trusted. The operator stays trusted for now. Changes nix.conf, so
  # the switch restarts nix-daemon. Rollback: delete this line.
  features.hardening.storeSigning.enable = true;
  # The operator out of nix.settings.trusted-users (#342, ADR-0007): paths reach muninn's
  # store because a fleet key signed them, not because tom is root-equivalent to the daemon.
  # Changes nix.conf, so the switch restarts nix-daemon.
  # Rollback: features.hardening.operatorTrusted = lib.mkForce true;
  features.hardening.operatorTrusted = false;
  features.monitoring.prometheus.enable = true;
  # vposture (#347, #351): the security scorecard and the exposure check, as its own
  # unprivileged user, into vposture.prom. muninn first, then drakkar, then mimir.
  # Rollback: delete this line.
  features.monitoring.vposture.enable = true;
  # muninn is an i7-10750H laptop: Intel UHD 630 (8086:9bc4, i915) plus an NVIDIA GTX 1650 Ti
  # (10de:1f95, on nouveau). It had amd.nix, which loads amdgpu into an initrd with no AMD
  # GPU. intel.nix brings i915 early KMS and the iHD VA-API driver; its Gen12-only runtimes
  # (vpl-gpu-rt, intel-compute-runtime) are inert on this Gen9.5 GPU. Takes effect for the
  # initrd at the next reboot. Rollback: back to features.nixos.graphics.amd.enable.
  features.nixos.graphics.intel.enable = true;

  # Anduril NixOS STIG V1R3, test-host. muninn is the fleet's STIG test host (ADR-0008): it
  # accounts for all 103 controls. The profile switches on base-safe's 68, configures 15
  # more, and excludes the rest in writing; the list and each reason are in
  # features/security/stig/profiles/test-host.nix. No other host enables it.
  #
  # Like mimir, two controls need a REBOOT, not just a switch: V-268092 (audit=1) and
  # V-268093 (audit_backlog_limit=65536) are kernel command line parameters. The report
  # renders them "Configured (pending reboot)" until muninn restarts.
  features.security.stig.profiles.test-host.enable = true;
  # vaudit (#403): auditd's log summarised per rule key and per day, for STIG evidence, into
  # vaudit.prom, vaudit.json (vposture's STIG card) and the evidence store; alerts on lost
  # records, auditd's space notices and gaps. muninn first (the full audit set), then
  # drakkar. Rollback: delete this line.
  features.security.vaudit.enable = true;
  # /etc is the upstream overlay, with the host's stateful files carried in and out (GH-185;
  # gate: etc-overlay-live-switch-muninn). Rollback: lib.mkForce false copies the state back out.
  features.nixos.etc-overlay.enable = true;
  # userborn writes /etc/passwd, group and shadow in place of update-users-groups.pl (#437,
  # as drakkar GH-187). Root is locked: switch over and roll back per docs/runbooks/userborn.md.
  # Rollback: delete this line, then userdel any user created while it was on.
  features.nixos.users.userborn.enable = true;

  # One microVM per agent session (ADR-0009, #353): three slots, `vagent run --slot N --branch
  # B`. muninn is the first host (#419, 2026-11-27). The way back to a host session is plain
  # `claude`. Rollback: `features.ai.agent-vm.enable = lib.mkForce false;`.
  # Measured on 2026-12-02 (#649): three slots at once, each building a crate, held 12.4 GiB of
  # VMM + virtiofsd RSS and left 13 GiB of 31 available (58 % used), no OOM kill. A fourth
  # (~4.3 GiB more) would pass 70 %; 3 of 4 GiB stays.
  # (Dotted, not an attribute set: bin/ci/feature-reachability reads `….enable = true`.)
  features.ai.agent-vm.enable = true;
  features.ai.agent-vm.operators = ["tom"];
  features.ai.agent-vm.slots = 3;
  features.ai.agent-vm.memory = 4096;
  features.ai.agent-vm.vcpu = 4;
  # Guests get a per-session bearer from vgateway, which uses tom's live login (as on drakkar).
  features.ai.agent-vm.gateway.enable = true;
  features.ai.agent-vm.gateway.credentialUser = "tom";
  features.ai.agent-vm.gateway.credentialFile = "/home/tom/.claude/.credentials.json";
  # vpilot, the operator's session daemon, as on drakkar: here mainly for the mesh, so vatlas
  # and `vpilot --remote muninn` on drakkar see and steer muninn's sessions (meshId in
  # common/fleet.nix). Sessions need tom's Claude Code login on muninn.
  # Rollback: delete this line.
  features.ai.vpilot.enable = true;
  # Secure Boot through lanzaboote (GH-184, ADR-0007 "Runbook: Secure Boot"). muninn goes
  # first, before drakkar (#208). lzbt replaces the Python systemd-boot installer and writes
  # signed UKIs; Secure Boot itself stays off in firmware until the keys are enrolled at the
  # machine. The deployer (vdeploy, after #437) applies it on merge. createKeys creates the
  # keys in /var/lib/sbctl (root, 0700) before lzbt signs, never over existing ones:
  # sbctl-keys.service in vdeploy's `test` step, the install hook as a guard in its `boot`
  # step. The unit writes the age backup /var/lib/sbctl-backup/sbctl-muninn.tar.age,
  # encrypted to the operator ssh keys (common/fleet.nix). Rollback is the first line: off
  # again, and the Python installer takes the ESP back (keys and backup stay).
  # Gate: checks.x86_64-linux.lanzaboote-vdeploy-vm-muninn (muninn's layout and hardening).
  features.hardening.secureBoot.enable = true;
  features.hardening.secureBoot.createKeys.enable = true;

  # vcache (#437): muninn serves its own store as a binary cache on its tailnet address
  # (fleet.cachePort), signed with a key made here at first start. Its public half is NOT
  # copied into common/fleet.nix (`cacheKey`), and muninn is `intermittent`, so it is in no
  # host's substituters (fleet.binaryCaches) and stays a vpush client of drakkar's cache.
  # Rollback: delete this line.
  features.nix.vcache.enable = true;
  # drakkar's features, minus the games and vci (the cache host's CI). Rollback: delete a line.
  # vbump: per-input flake.lock bumps, one PR each; bin/update/flake runs it (GH-189).
  features.cli.vbump.enable = true;
  # vtailnet (#657): the tailnet policy's lockout check and guarded apply.
  features.fleet.vtailnet.enable = true;
  # vwebbrowser (WebKitGTK), installed beside librewolf, which stays the default browser.
  features.network.vwebbrowser.enable = true;
  # vdaemon-proxy (GH-157): every nix-daemon op logged to the journal as JSON, forwarded
  # to the daemon (no conformance or native ops here; those are drakkar's).
  features.nix.vdaemon-proxy.enable = true;
  # vwatch (#348): STIG, OpenSSH and tracked upstreams watched daily, issues off (#608).
  features.security.vwatch.enable = true;
  # mimir's /data at /mnt/mimir, automounted over the tailnet (features/storage/nfs-client).
  features.storage.nfs-client.enable = true;
}
