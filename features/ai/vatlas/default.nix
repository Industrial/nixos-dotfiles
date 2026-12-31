# vatlas (Industrial/id_vatlas): the operator's native desktop graph browser for what the
# agents do. It reads vpilot's graph (ws://127.0.0.1:7817, bearer in
# $XDG_RUNTIME_DIR/vpilot/graph.token) when vpilot serves one, else vpilot's socket, and
# sends prompts, answers and stops back through vpilot (../vpilot). Run `vatlas`; `vatlas
# --demo` shows the scripted fleet. No service: it is a window the operator opens, from a
# terminal or from the desktop's launcher (GNOME: type `vatlas`), through its desktop entry.
#
# The fleet (vatlas 0.8): on a host of common/fleet.nix's `meshHosts`, ~/.config/vatlas/fleet
# lists every other mesh host's vpilot (`remote NAME TAILNET_IP:PORT`), and vatlas dials them
# as this host's mesh node, from vpilot's mesh directory (../vpilot: certificate, pinned
# peers, cookie). Acts are signed with the operator's ~/.ssh/id_ed25519 (its operatorKey).
# A host off the mesh gets no fleet file and shows only itself.
#
# The input is pinned to a release tag in flake.nix, and equilibrium moves that pin.
#
# Probe (no root): `vatlas --screenshot /tmp/vatlas.png` renders headlessly.
# Off on one host: `features.ai.vatlas.enable = lib.mkForce false;`.
{
  config,
  inputs,
  lib,
  pkgs,
  settings,
  ...
}: let
  fleet = import ../../../common/fleet.nix;
  host = config.networking.hostName;
  remotes = lib.filter (n: n != host) fleet.meshHosts;
  fleetText = ''
    # Generated from common/fleet.nix (features/ai/vatlas): the other hosts on vpilot's mesh.
    ${lib.concatMapStrings (n: "remote ${n} ${fleet.hosts.${n}.tailscaleIp}:${toString fleet.meshPort}\n") remotes}mesh-dir ${settings.userdir}/.local/state/vpilot/mesh
  '';

  # The launcher entry. Named after the window's app id (Wayland app_id, X11 WM_CLASS:
  # id_vatlas src/app.vlt `app_name`), so the shell matches the window to the entry.
  desktopItem = pkgs.makeDesktopItem {
    name = "vatlas";
    desktopName = "vatlas";
    startupWMClass = "vatlas";
    genericName = "Agent Graph";
    comment = "The agents' graph: sessions, hosts and what they do (vpilot)";
    exec = "vatlas";
    icon = "applications-system";
    categories = ["Development" "Utility"];
    keywords = ["atlas" "vpilot" "agents" "graph"];
    startupNotify = true;
  };
in {
  imports = [../../../lib/vfiles.nix];

  environment.systemPackages = [inputs.id_vatlas.packages.${pkgs.stdenv.hostPlatform.system}.default desktopItem];

  vfiles.files."${settings.userdir}/.config/vatlas/fleet" = lib.mkIf (lib.elem host fleet.meshHosts && remotes != []) {
    text = fleetText;
    user = settings.username;
  };
}
