# Colocated suite for features/cli/nixos-update-notifier.
#
# Evaluated against the real NixOS option tree. The notifier is Industrial/id_vnotify (#1032), the
# tag-pinned input built by lib/id-v.nix with the fleet's vdiff. It
# draws a desktop notification, so — unlike atuin's maintenance timer — it is the one user unit
# here that does want and follow the graphical session.
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;

  settings = {
    hostname = "probe";
    userdir = "/home/alice";
  };
  cfg = nixos.eval {
    modules = [./default.nix];
    inherit settings;
  };
  # The rollback: `nix store diff-closures` instead of vdiff.
  rolledBack = nixos.eval {
    modules = [./default.nix {features.cli.nixos-update-notifier.differ = "nix";}];
    inherit settings;
  };
  service = cfg.systemd.user.services.nixos-update-notifier;
  timer = cfg.systemd.user.timers.nixos-update-notifier;
  notifiers = builtins.filter (p: (p.pname or "") == "id_vnotify") cfg.environment.systemPackages;
  notifier = builtins.head notifiers;

  # Stubbed pkgs: which package file the feature calls, and with what.
  stub = {
    callPackage = path: args: {
      inherit path args;
      override = more: {
        inherit path;
        args = args // more;
      };
    };
    stdenv.hostPlatform.system = "x86_64-linux";
  };
  # vdiff comes from Industrial/id_vdiff's flake input.
  vdiffInput = {id_vdiff.packages.x86_64-linux.default = "id_vdiff";};
  stubbed =
    (import ./default.nix {
      pkgs = stub;
      inherit lib settings;
      inputs = vdiffInput;
      config.features.cli.nixos-update-notifier.differ = "vdiff";
    }).config.environment.systemPackages;

  # The lock-bump workflow: vbump's, the only one (GH-247).
  workflow = builtins.readFile ./../../../.github/workflows/vbump.yml;
  # vbump's branch name per input (`branch_of`), read from its source for the same reason.
  vbumpBody = builtins.readFile (nixos.flakeInputs.id_vbump.outPath + "/src/body.vlt");
in
  assay.suite "features-cli-nixos-update-notifier" {
    installsTheNotifier = assay.eq (nixos.hasPackage cfg "id_vnotify") true;
    # id_vnotify's nix/package.nix from the locked input, with Industrial/id_vdiff's vdiff.
    installsTheCrate = assay.eq (map (p: p.path) stubbed) ["${nixos.flakeInputs.id_vnotify.outPath}/nix/package.nix"];
    onlyVdiffIsPassed = assay.eq (map (p: p.args) stubbed) [{vdiff = "id_vdiff";}];
    installedOnce = assay.eq (builtins.length notifiers) 1;

    # vdiff took over from `nix store diff-closures` (GH-207): the default differ, run from its
    # absolute store path (the wrapper's NIXOS_UPDATE_VDIFF), with nothing to opt into.
    diffsWithVdiffByDefault = assay.eq service.environment.NIXOS_UPDATE_DIFFER "vdiff";
    vdiffIsAnAbsoluteStorePath =
      assay.eq (lib.hasInfix (builtins.unsafeDiscardStringContext "--set-default NIXOS_UPDATE_VDIFF ${lib.getExe notifier.passthru.vdiff}") notifier.postInstall) true;
    vdiffIsTheFleetsVdiff = assay.eq notifier.passthru.vdiff.outPath nixos.flakeInputs.id_vdiff.packages.x86_64-linux.default.outPath;
    # One option rolls back to Nix's own differ.
    nixDifferIsTheRollback =
      assay.eq rolledBack.systemd.user.services.nixos-update-notifier.environment.NIXOS_UPDATE_DIFFER "nix";

    # A user unit so notifications reach the session D-Bus.
    hasUserTimer = assay.eq (cfg.systemd.user.timers ? nixos-update-notifier) true;
    serviceIsOneshot = assay.eq service.serviceConfig.Type "oneshot";
    runsTheInstalledBinary =
      assay.eq (builtins.match "/nix/store/[a-z0-9]+-id_vnotify-[^/]+/bin/nixos-update-notifier" service.serviceConfig.ExecStart != null) true;
    followsTheGraphicalSession =
      assay.eq [service.wants service.after] [["graphical-session.target"] ["graphical-session.target"]];

    # The flake it checks is the user's checkout, for this host.
    checksTheUsersCheckout = assay.eq service.environment.NIXOS_UPDATE_FLAKE "/home/alice/.dotfiles";
    checksThisHost = assay.eq service.environment.NIXOS_UPDATE_HOSTNAME "probe";
    comparesAgainstTheRunningSystem = assay.eq service.environment.NIXOS_UPDATE_CURRENT "/run/current-system";
    # A pending reboot is the running system differing from the booted one.
    comparesAgainstTheBootedSystem = assay.eq service.environment.NIXOS_UPDATE_BOOTED "/run/booted-system";
    # Open lock-bump PRs are looked up on this (public) repo. The notifier matches head.ref by
    # prefix (src/lib/pending.rs is_lock_branch): the branch itself, or `<branch>-<input>`.
    reportsOpenLockPrs = assay.eq service.environment.NIXOS_UPDATE_GITHUB_REPO "Industrial/nixos-dotfiles";
    # The PRs come from vbump's workflow, on `<branch>-<input>` (the legacy single-PR
    # workflow was deleted in GH-247; the bare branch still matches, for its rollback) ...
    lockBranchMatchesTheWorkflow =
      assay.eq (lib.hasInfix "`${service.environment.NIXOS_UPDATE_LOCK_BRANCH}-<input>`" workflow) true;
    # ... and `<branch>-` is what vbump puts before each input's name (GH-200).
    lockBranchIsVbumpsPrefix =
      assay.eq (lib.hasInfix "\"${service.environment.NIXOS_UPDATE_LOCK_BRANCH}-{safe}\"" vbumpBody) true;
    # Building the closure is heavy; it must not fight interactive use.
    runsAtLowPriority = assay.eq [service.serviceConfig.Nice service.serviceConfig.IOSchedulingClass] [10 "idle"];

    timerIsWanted = assay.eq timer.wantedBy ["timers.target"];
    timerIsDailyAtNine = assay.eq timer.timerConfig.OnCalendar "*-*-* 09:00:00";
    timerCatchesUp = assay.eq timer.timerConfig.Persistent true;
  }
