# Assay: fleet remote builder client — offloads builds to the online fleet builders.
let
  assay = import ../../common/assay/default.nix;
  nixos = import ../../common/assay/nixos.nix;
  fleet = import ../../common/fleet.nix;
  cfg = nixos.eval {modules = [./nix-remote-builder-client.nix];};
  machines = cfg.nix.buildMachines;
  hostNames = map (m: m.hostName) machines;
  sshConfig = cfg.programs.ssh.extraConfig;
  # Offline (huginn) and intermittent (muninn) hosts: never a builder for clients.
  notServing = builtins.filter (n: !(fleet.servesClients n)) fleet.order;
in
  assay.suite "nix-remote-builder-client" {
    enablesDistributed = assay.eq cfg.nix.distributedBuilds true;
    # huginn is offline and muninn intermittent (common/fleet.nix, GH-252, GH-356).
    targetsFleetBuilders = assay.eq hostNames ["drakkar"];
    targetsOnlyTheFleetsBuilders = assay.eq hostNames (map (b: b.name) fleet.builders);

    # A dead builder costs a TCP timeout per derivation (GH-252): neither an offline nor
    # an intermittent host is listed.
    noOfflineBuilder = assay.eq [notServing (builtins.filter (n: builtins.elem n notServing) hostNames)] [["huginn" "muninn"] []];

    # drakkar is the big box: it alone takes big-parallel jobs and is preferred.
    onlyDrakkarBigParallel =
      assay.eq
      (map (m: m.hostName) (builtins.filter (m: builtins.elem "big-parallel" m.supportedFeatures) machines))
      ["drakkar"];

    # Builders log in as the operator with the operator's key.
    sshAsOperator = assay.eq (builtins.all (m: m.sshUser == nixos.defaultSettings.username) machines) true;
    usesSubstitutes = assay.eq cfg.nix.settings.builders-use-substitutes true;

    # Every builder gets a 5 s ssh ConnectTimeout in the system ssh_config, so one dead
    # builder cannot stall a build for minutes (GH-252).
    connectTimeoutForEveryBuilder =
      assay.eq
      (builtins.match ".*Host ${builtins.concatStringsSep " " hostNames}\n +ConnectTimeout 5\n.*" sshConfig != null)
      true;
  }
