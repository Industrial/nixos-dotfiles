# Colocated suite for features/ai/vatlas: the package is installed, and nothing runs by itself.
# On a mesh host the operator's fleet file lists the other mesh hosts' vpilot; off the mesh
# there is none.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  fleet = import ../../../common/fleet.nix;

  cfg = nixos.eval {modules = [./default.nix];};
  drakkar = nixos.eval {modules = [./default.nix {networking.hostName = "drakkar";}];};
  path = "${nixos.defaultSettings.userdir}/.config/vatlas/fleet";
  file = drakkar.vfiles.files.${path};
  inherit (nixos) lib;
  # Read from the derivation's `text`, not its output: no import-from-derivation.
  desktopFiles = builtins.filter (p: (p.name or "") == "vatlas.desktop") cfg.environment.systemPackages;
  desktopLines = lib.splitString "\n" (builtins.head desktopFiles).text;
  hasLine = l: builtins.elem l desktopLines;
in
  assay.suite "ai-vatlas" {
    installed = assay.eq (builtins.any (p: (p.pname or "") == "id_vatlas") cfg.environment.systemPackages) true;
    noService = assay.eq [(cfg.systemd.services ? vatlas) (cfg.systemd.user.services ? vatlas)] [false false];

    # The launcher entry (GNOME: type `vatlas`): it runs the binary, and is named after the
    # window's app id (id_vatlas src/app.vlt `app_name`), so the shell matches the window to it.
    desktopItemInstalled = assay.eq (builtins.length desktopFiles) 1;
    desktopItemExec = assay.eq (hasLine "Exec=vatlas") true;
    desktopItemName = assay.eq (hasLine "Name=vatlas") true;
    desktopItemWMClass = assay.eq (hasLine "StartupWMClass=vatlas") true;

    offMeshNoFleetFile = assay.eq (cfg.vfiles.files ? ${path}) false;
    fleetFileOwnedByTheOperator = assay.eq file.user nixos.defaultSettings.username;
    fleetFileListsMimirAndMuninn = assay.eq file.text ''
      # Generated from common/fleet.nix (features/ai/vatlas): the other hosts on vpilot's mesh.
      remote mimir ${fleet.hosts.mimir.tailscaleIp}:${toString fleet.meshPort}
      remote muninn ${fleet.hosts.muninn.tailscaleIp}:${toString fleet.meshPort}
      mesh-dir ${nixos.defaultSettings.userdir}/.local/state/vpilot/mesh
    '';
  }
