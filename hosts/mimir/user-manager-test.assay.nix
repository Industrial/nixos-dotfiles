# Colocated suite for ./user-manager-test.nix. Evaluates the test's node (no VM is booted here;
# `nix build .#checks.x86_64-linux.mimir-user-manager-after-data` runs it), so these claims pin
# that the gate boots mimir's own configuration with the real /data entry and mimir's device
# timeout, that its switch target is the same host without the drop-in, and the steps that make
# it a gate.
let
  assay = import ../../common/assay/default.nix;
  nixos = import ../../common/assay/nixos.nix;
  inputs = nixos.flakeInputs;
  pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
  inherit (nixos) lib;

  test = import ./user-manager-test.nix {inherit pkgs inputs;};
  node = test.nodes.machine;
  without = node.mimirUserManager.without.config;
  source = test.config.testScriptString;
  has = needle: lib.hasInfix needle source;
in
  assay.suite "mimir-user-manager-after-data" {
    named = assay.eq test.name "vm-test-run-mimir-user-manager-after-data";
    # The host's own configuration, carrying the drop-in under test.
    bootsMimir = assay.eq node.networking.hostName "mimir";
    carriesTheDropin = assay.eq [node.mimirUserManager.isWithout node.mimir.userManagerAfterData] [false true];
    # /data as mimir declares it (qemu-vm drops the host's fileSystems; the test puts it back).
    realDataEntry = let
      pick = fs: {inherit (fs) device fsType options;};
    in
      assay.eq (pick node.fileSystems."/data") (pick (import ./filesystems.nix).fileSystems."/data");
    dataIsNofail = assay.eq (builtins.elem "nofail" node.fileSystems."/data".options) true;
    mimirsDeviceTimeout = assay.eq node.systemd.settings.Manager.DefaultDeviceTimeoutSec "90s";
    tomLingers = assay.eq node.users.users.tom.linger true;
    # The switch target differs only in the drop-in.
    switchTargetHasNoDropin = assay.eq (without.systemd.units ? "user@1000.service") false;
    switchTargetSameHost = assay.eq without.networking.hostName "mimir";

    # The steps that make this a gate.
    tomLogsInWhileDataFailed = assay.eq (has "tom could not log in while /data failed") true;
    managerStartsAfterTheFailedJob = assay.eq (has "user manager started before data.mount's job ended") true;
    nfsRefusesEmptyData = assay.eq (has "machine.fail(\"systemctl is-active nfs-server.service\")") true;
    managerStartsAfterTheMount = assay.eq (has "user manager started before /data was mounted") true;
    unitsLoadWithoutReload = assay.eq (has "needed a restart") true;
    switchesLeaveTheManagerAlone = assay.eq (has "touched the manager") true;
  }
