# Atlas (Industrial/id_vatlas): the operator's native desktop graph browser for what the
# agents do. It reads vpilot's graph (ws://127.0.0.1:7817, bearer in
# $XDG_RUNTIME_DIR/vpilot/graph.token) when vpilot serves one, else vpilot's socket, and
# sends prompts, answers and stops back through vpilot (../vpilot). Run `atlas`; `atlas
# --demo` shows the scripted fleet. No service: it is a window the operator opens.
#
# The input is pinned to a release tag in flake.nix, and equilibrium moves that pin.
#
# Probe (no root): `atlas --screenshot /tmp/atlas.png` renders headlessly.
# Off on one host: `features.ai.atlas.enable = lib.mkForce false;`.
{
  inputs,
  pkgs,
  ...
}: {
  environment.systemPackages = [inputs.id_vatlas.packages.${pkgs.stdenv.hostPlatform.system}.default];
}
