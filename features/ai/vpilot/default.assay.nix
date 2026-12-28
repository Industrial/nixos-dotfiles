# Colocated suite for features/ai/vpilot: the daemon is the operator's user service, it
# starts with the session, and it records facts in the operator's own state directory. On a
# mesh host it listens on its tailnet address, pins every mesh host, trusts the operator
# keys and gets its key and the cookie from sops; off the mesh it does none of that.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  fleet = import ../../../common/fleet.nix;

  cfg = nixos.eval {modules = [./default.nix];};
  unit = cfg.systemd.user.services.vpilot;

  on = host: nixos.eval {modules = [./default.nix {networking.hostName = host;}];};
  muninn = on "muninn";
  mUnit = muninn.systemd.user.services.vpilot;
  mimir = on "mimir";
  huginn = on "huginn";
in
  assay.suite "ai-vpilot" {
    enabled = assay.eq cfg.services.id_vpilot.enable true;
    userServiceNotSystem = assay.eq [(cfg.systemd.user.services ? vpilot) (cfg.systemd.services ? vpilot)] [true false];
    startsWithTheSession = assay.eq (builtins.elem "default.target" unit.wantedBy) true;
    factsInOwnState = assay.eq (lib.hasInfix "--facts %h/.local/state/vpilot/facts.jsonl" unit.serviceConfig.ExecStart) true;
    vmBackendUsesTheHostWrapper = assay.eq cfg.services.id_vpilot.vagent "vagent";

    # Off the mesh (a host with no meshId, huginn, or not in the fleet): no listener, no secrets.
    offMeshNoListener = assay.eq [cfg.services.id_vpilot.mesh.listen huginn.services.id_vpilot.mesh.listen] [null null];
    offMeshNoSecrets = assay.eq [(cfg.sops.secrets ? vpilot-mesh-key) (huginn.sops.secrets ? vpilot-mesh-key)] [false false];

    # On the mesh: the tailnet address and the fleet's mesh port, nothing wider.
    listensOnTheTailnet = assay.eq muninn.services.id_vpilot.mesh.listen "${fleet.hosts.muninn.tailscaleIp}:${toString fleet.meshPort}";
    meshArgsInTheUnit = assay.eq (lib.all (s: lib.hasInfix s mUnit.serviceConfig.ExecStart) ["--mesh-listen" "--mesh-dir %h/.local/state/vpilot/mesh" "--operators"]) true;
    operatorsAreTheOnlineFleetKeys = assay.eq muninn.services.id_vpilot.mesh.operators fleet.meshOperatorKeys;
    offlineHostsAreNotOperators = assay.eq (builtins.elem fleet.hosts.huginn.operatorKey muninn.services.id_vpilot.mesh.operators) false;
    secretsAreTheOperators = assay.eq (map (k: {inherit (muninn.sops.secrets.${k}) owner mode;}) ["vpilot-mesh-key" "vpilot-mesh-cookie"]) [
      {
        owner = "tom";
        mode = "0400";
      }
      {
        owner = "tom";
        mode = "0400";
      }
    ];
    keyFromTheHostFile = assay.eq (lib.hasSuffix "muninn.json" (toString muninn.sops.secrets.vpilot-mesh-key.sopsFile)) true;
    cookieFromTheSharedFile = assay.eq (lib.hasSuffix "shared.json" (toString muninn.sops.secrets.vpilot-mesh-cookie.sopsFile)) true;
    onlyTheOperatorsManager = assay.eq mUnit.unitConfig.ConditionUser "tom";
    linksTheMeshDirBeforeStart = assay.eq (map (lib.hasInfix "vpilot-mesh-link") mUnit.serviceConfig.ExecStartPre) [true];
    # mimir joined the mesh (the trading host; agent stack as on drakkar and muninn).
    mimirListensOnItsTailnetAddress = assay.eq mimir.services.id_vpilot.mesh.listen "${fleet.hosts.mimir.tailscaleIp}:${toString fleet.meshPort}";
    mimirKeyFromItsHostFile = assay.eq (lib.hasSuffix "mimir.json" (toString mimir.sops.secrets.vpilot-mesh-key.sopsFile)) true;
    mimirDrakkarAndMuninnOnTheMesh = assay.eq fleet.meshHosts ["mimir" "drakkar" "muninn"];
  }
