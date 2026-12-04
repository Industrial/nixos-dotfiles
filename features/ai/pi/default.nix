# Pi — minimal, extensible terminal coding agent (MIT). https://pi.dev
#
# Chosen (owner, 2026-12-03) as the harness for local models: a short system prompt and
# four default tools leave a small model's context for the code, and it talks to the
# llama.cpp router natively (features/ai/llama-server listens on 127.0.0.1:9931, Pi's
# default).
#
# CONFIG LIVES HERE: ./settings.json is linked to ~/.pi/agent/settings.json from the
# checkout (vfiles, out-of-store), so an edit in this directory applies at the next `pi`;
# the committed copy stands in while the checkout is missing. Add further Pi config files
# (mcp.json, models.json, ...) the same way.
#
# Pi writes settings.json itself (e.g. lastChangelogVersion after an upgrade) with a plain
# writeFileSync, which follows the link: such writes land in this file and show up in
# `git status`. Its lock (settings.json.lock, realpath: false) stays in ~/.pi/agent.
#
# Pi asks for no approval before tool calls (docs/security.md upstream): it acts with the
# full permissions of the user running it.
{
  pkgs,
  settings,
  ...
}: let
  piDir = "${settings.userdir}/.dotfiles/features/ai/pi";
  agentDir = "${settings.userdir}/.pi/agent";
in {
  environment.systemPackages = [pkgs.pi-coding-agent];

  imports = [../../../lib/vfiles.nix];

  vfiles.files."${agentDir}/settings.json" = {
    source = "${piDir}/settings.json";
    fallback = ./settings.json;
    user = settings.username;
  };

  # The pre-vfiles equivalent, kept for the rollback (features.nixos.vfiles off).
  vfiles.legacy.linkPiSettings = {
    text = ''
      mkdir -p ${agentDir}
      ln -sfn ${piDir}/settings.json ${agentDir}/settings.json
      chown -h ${settings.username}:users ${agentDir}/settings.json
    '';
  };
}
