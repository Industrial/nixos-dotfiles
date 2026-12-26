# vrun (Industrial/id_vrun, #946): run a command and print its output without the noise.
# Progress and passes are folded into counts, every error, warning and failure stays, and
# the raw output is one printed path away (~/.local/state/vrun, mode 0600, bounded
# retention). It is the lossless successor to lean-ctx's shell compression (#662), which
# dropped search hits, authors, dates and hosts.
#
# `vrun hook pre-tool-use` is a Claude Code PreToolUse hook for Bash: it puts
# `2>&1 | vrun filter KIND` behind the commands it has a filter for and decides nothing
# about permissions. claude-setup's settings.json wires it, so this package must be live on
# a host before a claude-setup that calls it is. VRUN_DISABLED=1 turns it off for a session.
#
# The input is pinned to a release tag in flake.nix, and equilibrium moves that pin.
#
# Imported by features/ai/claude-code, like ../vctx. lean-ctx stays installed until its
# shell role is retired separately. Off on one host: `features.ai.vrun.enable =
# lib.mkForce false;`.
{
  inputs,
  pkgs,
  ...
}: {
  environment.systemPackages = [inputs.id_vrun.packages.${pkgs.stdenv.hostPlatform.system}.default];
}
