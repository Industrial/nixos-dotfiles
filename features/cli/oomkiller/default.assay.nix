# Colocated suite for features/cli/oomkiller/default.nix — the oomkiller daemon as a system
# service, from Industrial/id_voomkiller's NixOS module (the id_voomkiller flake input,
# resolved from flake.lock).
#
# A memory guard that is not running is no guard: the claims pin that it starts at boot, comes
# back when it dies, runs the binary this feature installs, and as the operator, whose
# processes are the only ones it may kill.
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;

  cfg = nixos.eval {
    modules = [./default.nix];
    settings.username = "alice";
  };
  service = cfg.systemd.services.oomkiller;
in
  assay.suite "oomkiller" {
    installsTheDaemon = assay.eq (nixos.hasPackage cfg "id_voomkiller") true;

    startsAtBoot = assay.eq service.wantedBy ["multi-user.target"];
    runsTheInstalledBinary =
      assay.eq (builtins.match "/nix/store/[a-z0-9]+-id_voomkiller-[^/]+/bin/oomkiller" service.serviceConfig.ExecStart != null) true;
    isALongRunningService = assay.eq service.serviceConfig.Type "simple";
    restartsWhenItDies = assay.eq [service.serviceConfig.Restart service.serviceConfig.RestartSec] ["always" "5s"];
    runsAsTheConfiguredUser = assay.eq service.serviceConfig.User "alice";
    # New with the upstream module: no capabilities, no network.
    isHardened = assay.eq [service.serviceConfig.NoNewPrivileges service.serviceConfig.CapabilityBoundingSet service.serviceConfig.PrivateNetwork] [true "" true];
  }
