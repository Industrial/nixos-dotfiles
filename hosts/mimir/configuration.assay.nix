# Colocated suite for hosts/mimir/configuration.nix — which profiles and features mimir
# switches on, evaluated through the option layer. Hardware/disk files set real NixOS
# options and are covered by their own suites, so they are disabled here.
let
  assay = import ../../common/assay/default.nix;
  nixos = import ../../common/assay/nixos.nix;
  inherit (nixos) lib;
  features = import ../../lib/features.nix {inherit lib;};
  cfg = features.evalSelection {
    modules = [
      ./configuration.nix
      {disabledModules = [./disko.nix ./filesystems.nix ./hardware.nix];}
    ];
  };
  has = f: builtins.elem f (features.enabledFeatures cfg);
in
  assay.suite "configuration" {
    enablesBase = assay.eq cfg.profiles.base.enable true;
    enablesFleetAccess = assay.eq (has "fleet.remote-access") true;
    enablesNfsServer = assay.eq (has "storage.nfs-server") true;
    # vposture, last (#347, #351).
    vposture = assay.eq (has "monitoring.vposture") true;
    # SMART self-tests, one RAID member's long test per week.
    smartdStaggered = assay.eq [(has "monitoring.smartd") (builtins.length cfg.features.monitoring.smartd.longTestDevices)] [true 4];

    # mimir is the always-on host, so it carries the RustDesk signal/relay for the fleet.
    enablesRemoteDesktopRelay = assay.eq (has "fleet.remote-desktop-relay") true;

    # The STIG base-safe baseline lives here and nowhere else (ADR-0004).
    enablesStigBaseSafe = assay.eq (has "security.stig.profiles.base-safe") true;

    # mimir offloads builds rather than serving them.
    buildClientNotServer = assay.eq [(has "fleet.nix-remote-builder-client") (has "fleet.nix-remote-builder-server")] [true false];
    # Through vbuild, which works against a builder that does not trust tom (#342).
    vbuildIsTheBuildHook = assay.eq (has "fleet.vbuild") true;

    noGaming = assay.eq cfg.profiles.gaming.enable false;

    # The desktop profile brings GNOME and Hyprland; mimir keeps GNOME only.
    gnomeWithoutHyprland = assay.eq [(has "window-manager.gnome") (has "window-manager.hyprland")] [true false];

    # vdeploy deploys mimir (GH-160): the vdeploy role in common/fleet.nix, with vhealth
    # for its health checks. comin is gone (GH-225; hosts/fleet.assay.nix checks the
    # evaluated services).
    deploysWithVdeploy = assay.eq [(has "nix.vdeploy") (has "nix.vhealth") (has "fleet.comin")] [true true false];
    aDeployHost = assay.eq ((import ../../common/fleet.nix).hasRole "vdeploy" "mimir") true;
    vdeployRollsBack = let
      off = features.evalSelection {
        modules = [
          ./configuration.nix
          {disabledModules = [./disko.nix ./filesystems.nix ./hardware.nix];}
          {features.nix.vdeploy.enable = nixos.lib.mkForce false;}
        ];
      };
      on = f: builtins.elem f (features.enabledFeatures off);
    in
      assay.eq [(on "nix.vdeploy") (on "fleet.comin")] [false false];
    # The agent stack, sized for the trading host: 2 slots of 4 GiB and 4 vCPU, model traffic
    # through vgateway on tom's live login, as on drakkar.
    enablesAgentVm = let
      a = cfg.features.ai.agent-vm;
    in
      assay.eq [(has "ai.agent-vm") a.operators a.slots a.memory a.vcpu a.gateway.enable a.gateway.credentialUser] [true ["tom"] 2 4096 4 true "tom"];
    # NetworkManager runs the traders' uplink: its config must not change, so udev keeps the taps.
    tapsOutOfNetworkManagerByUdev = assay.eq cfg.features.virtualisation.microvm-host.tapsUnmanagedBy "udev";
    # vpilot on the mesh (mimir has a meshId), and Claude Code for tom's login and the guard.
    enablesVpilotOnTheMesh = let
      fleet = import ../../common/fleet.nix;
    in
      assay.eq [(has "ai.vpilot") (has "ai.claude-code") (builtins.elem "mimir" fleet.meshHosts) fleet.hosts.mimir.tailscaleIp] [true true true "100.103.79.41"];
    # Host sessions (vpilot's children) are capped in agents.slice, away from the traders.
    hostSessionsInAgentsSlice = assay.eq [(has "ai.agents-slice") cfg.features.ai.agents-slice.memoryMax cfg.systemd.user.services.vpilot.serviceConfig.Slice] [true "8G" "agents.slice"];
    # No vatlas window and no paseo on the trading host: only what the stack needs.
    noAtlasNoPaseo = assay.eq [(has "ai.vatlas") (has "ai.paseo") cfg.profiles.ai.enable] [false false false];
    # /etc on the overlay, mutable, state carried across (GH-185).
    etcOnTheOverlay = assay.eq (has "nixos.etc-overlay") true;
    # The fleet default is `performance`; mimir's CPU sat at its thermal limit on it.
    # amd-pstate-epp (active) has only performance and powersave: schedutil is refused.
    powersaveGovernor = assay.eq cfg.powerManagement.cpuFreqGovernor "powersave";
    # The EPP is written after the governor, which is the only order the driver accepts.
    # (ExecStart needs pkgs, which a selection-only evaluation has not; the host build
    # covers it.)
    eppAfterGovernor =
      assay.eq
      [cfg.systemd.services.cpufreq-epp.after cfg.systemd.services.cpufreq-epp.requires cfg.systemd.services.cpufreq-epp.description]
      [["cpufreq.service"] ["cpufreq.service"] "CPU energy-performance preference: balance_performance"];
    # Rollback: lib.mkForce false turns it off; that generation carries the state back out
    # (features/nixos/etc-overlay/default.assay.nix rollbackCarriesOut, and the VM gate).
    etcOverlayRollsBack = let
      off = features.evalSelection {
        modules = [
          ./configuration.nix
          {disabledModules = [./disko.nix ./filesystems.nix ./hardware.nix];}
          {features.nixos.etc-overlay.enable = nixos.lib.mkForce false;}
        ];
      };
    in
      assay.eq (builtins.elem "nixos.etc-overlay" (features.enabledFeatures off)) false;
  }
