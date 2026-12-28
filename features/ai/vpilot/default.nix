# vpilot (Industrial/id_vpilot): a user daemon that drives the operator's real, interactive
# Claude Code sessions, on the host or (with `vpilot start --slot N`) in an agent microVM
# through vagent (../agent-vm), and serves them on `$XDG_RUNTIME_DIR/vpilot/api.sock`
# (0600) to the CLI and to vatlas. It adds no model calls, MCP servers, tools or prompt text
# to a session: input goes in through the terminal, events come out of hooks and the
# transcript. Session facts (sessions, turns, tool calls, permission requests) are appended
# to ~/.local/state/vpilot/facts.jsonl.
#
# The mesh (vpilot 0.8): on a host of common/fleet.nix's `meshHosts` (a meshId and a tailnet
# address) whose secrets are in sops, the daemon also serves its API and graph to the other
# hosts over id_effect's mesh, on its tailnet address, port `fleet.meshPort` (UDP, QUIC;
# allow.vpilotMesh in the exposure list, a grant in tailscale/policy.nix). Three locks:
#   - mutual TLS with pinned certificates. The host's identity was generated ahead of time:
#     the certificate is ./mesh/<host>.crt, its fingerprint the host's `meshId`, the key
#     `vpilot-mesh-key` in secrets/hosts/<host>.json. `peers` pins every mesh host's meshId,
#     so a new host is a fleet.nix line, a certificate and a sops key, no hand step on any
#     host;
#   - the cluster cookie, `vpilot-mesh-cookie` in secrets/shared.json;
#   - acts (start, send, answer, stop ...) only signed by an operator key: fleet.nix's
#     operatorKey values. Every other pinned peer only reads.
# The mesh directory is vpilot's default, ~/.local/state/vpilot/mesh, so the clients on the
# host (`vpilot --remote HOST`, vatlas) dial as the same pinned node with no flags. Before
# each start the unit links the four files there (node.key and cookie from /run/secrets,
# owner the operator, 0400; node.crt and peers from the store).
#
# The input is pinned to a release tag in flake.nix, and equilibrium moves that pin.
#
# Probe (no root): `systemctl --user status vpilot`; `vpilot ls`; `vpilot mesh-id` (the
# host's meshId); from another mesh host `vpilot --remote HOST ls`.
# Off on one host: `features.ai.vpilot.enable = lib.mkForce false;`. The mesh alone: drop
# the host's meshId from common/fleet.nix.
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
  hostFile = ../../../secrets/hosts + "/${host}.json";
  sharedFile = ../../../secrets/shared.json;
  hasKey = file: key: builtins.pathExists file && (lib.importJSON file) ? ${key};
  certFile = ./mesh + "/${host}.crt";

  # On the mesh: in meshHosts, a sops host, with its certificate, its key and the cookie.
  meshOn =
    lib.elem host fleet.meshHosts
    && lib.elem host fleet.sopsHosts
    && builtins.pathExists certFile
    && hasKey hostFile "vpilot-mesh-key"
    && hasKey sharedFile "vpilot-mesh-cookie";

  peers = pkgs.writeText "vpilot-mesh-peers" (lib.concatMapStrings (n: "${fleet.hosts.${n}.meshId} ${n}\n") fleet.meshHosts);

  linkMesh = pkgs.writeShellScript "vpilot-mesh-link" ''
    set -eu
    d="$HOME/.local/state/vpilot/mesh"
    ${pkgs.coreutils}/bin/install -d -m 0700 "$d"
    ${pkgs.coreutils}/bin/ln -sfn ${config.sops.secrets.vpilot-mesh-key.path} "$d/node.key"
    ${pkgs.coreutils}/bin/ln -sfn ${config.sops.secrets.vpilot-mesh-cookie.path} "$d/cookie"
    ${pkgs.coreutils}/bin/ln -sfn ${certFile} "$d/node.crt"
    ${pkgs.coreutils}/bin/ln -sfn ${peers} "$d/peers"
  '';
in {
  # sops-nix's module (a path, so importing it beside features/security/sops is one import):
  # the sops.secrets below must exist as options wherever this feature evaluates.
  imports = [inputs.id_vpilot.nixosModules.default inputs.sops-nix.nixosModules.sops];

  services.id_vpilot = {
    enable = true;
    autoStart = true;
    claude = "${pkgs.claude-code}/bin/claude";
    facts = "%h/.local/state/vpilot/facts.jsonl";
    mesh = lib.mkIf meshOn {
      listen = "${fleet.hosts.${host}.tailscaleIp}:${toString fleet.meshPort}";
      dir = "%h/.local/state/vpilot/mesh";
      operators = fleet.meshOperatorKeys;
    };
  };

  sops.secrets = lib.mkIf meshOn {
    vpilot-mesh-key = {
      sopsFile = hostFile;
      owner = settings.username;
      mode = "0400";
    };
    vpilot-mesh-cookie = {
      sopsFile = sharedFile;
      owner = settings.username;
      mode = "0400";
    };
  };

  systemd.user.services.vpilot = lib.mkIf meshOn {
    # The secrets are the operator's: another account's vpilot would fail on them, and the
    # mesh port is one per host.
    unitConfig.ConditionUser = settings.username;
    serviceConfig.ExecStartPre = ["${linkMesh}"];
  };
}
