# vtailnet (Industrial/id_vtailnet, #657, #1032): the tailnet policy's tool, in place of
# tailscale/apply.sh and tailscale/lockout-check.sh (#352). `vtailnet check` probes the
# fleet from every online member; `vtailnet apply --yes` is the guarded apply (save the
# live policy, validate, check before, post with If-Match, check after, roll back).
# docs/runbooks/tailnet-policy.md says how and when.
#
# The wrapper passes this revision's policy (tailscale/policy.hujson) and fleet facts
# (tailscale/facts.nix, from common/fleet.nix, with this host's operator) from the store,
# and keeps saved live policies in ~/.local/state/vtailnet (0700). Options given on the
# command line come after, so `--policy FILE` from a checkout wins.
#
# Nothing here runs as a service or needs root: the operator runs it. Applying needs a
# Tailscale credential in the environment (#352, needs-human).
#
# Rollback: disable this feature (the package goes); the bash scripts come back only with
# a revert of the commit that retired them.
{
  config,
  inputs,
  lib,
  pkgs,
  settings,
  ...
}: let
  vtailnetPkg = inputs.id_vtailnet.packages.${pkgs.stdenv.hostPlatform.system}.default;
  facts = pkgs.writeText "vtailnet-facts.json" (builtins.toJSON ((import ../../tailscale/facts.nix) // {user = settings.username;}));
  policy = ../../tailscale/policy.hujson;
  # What the probe scripts run, here and (by the same names) on the other members.
  path = lib.makeBinPath [
    pkgs.bash
    pkgs.coreutils
    pkgs.curl
    pkgs.diffutils
    config.programs.ssh.package
    config.services.tailscale.package
    config.nix.package
  ];
  vtailnet = pkgs.writeShellScriptBin "vtailnet" ''
    export PATH=${path}''${PATH:+:$PATH}
    exec ${vtailnetPkg}/bin/vtailnet --policy ${policy} --facts ${facts} --state "''${XDG_STATE_HOME:-$HOME/.local/state}/vtailnet" "$@"
  '';
in {
  environment.systemPackages = [vtailnet];
}
