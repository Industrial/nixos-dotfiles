# Colocated suite for features/ai/atlas: the package is installed, and nothing runs by itself.
# On a mesh host the operator's fleet file lists the other mesh hosts' vpilot; off the mesh
# there is none.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  fleet = import ../../../common/fleet.nix;

  cfg = nixos.eval {modules = [./default.nix];};
  drakkar = nixos.eval {modules = [./default.nix {networking.hostName = "drakkar";}];};
  path = "${nixos.defaultSettings.userdir}/.config/atlas/fleet";
  file = drakkar.vfiles.files.${path};
in
  assay.suite "ai-atlas" {
    installed = assay.eq (builtins.any (p: (p.pname or "") == "id_vatlas") cfg.environment.systemPackages) true;
    noService = assay.eq [(cfg.systemd.services ? atlas) (cfg.systemd.user.services ? atlas)] [false false];

    offMeshNoFleetFile = assay.eq (cfg.vfiles.files ? ${path}) false;
    fleetFileOwnedByTheOperator = assay.eq file.user nixos.defaultSettings.username;
    fleetFileListsMimirAndMuninn = assay.eq file.text ''
      # Generated from common/fleet.nix (features/ai/atlas): the other hosts on vpilot's mesh.
      remote mimir ${fleet.hosts.mimir.tailscaleIp}:${toString fleet.meshPort}
      remote muninn ${fleet.hosts.muninn.tailscaleIp}:${toString fleet.meshPort}
      mesh-dir ${nixos.defaultSettings.userdir}/.local/state/vpilot/mesh
    '';
  }
