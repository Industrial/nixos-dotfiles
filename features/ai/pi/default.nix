# Pi — minimal, extensible terminal coding agent (MIT). https://pi.dev
#
# Chosen (owner, 2026-12-03) as the harness for local models: a short system prompt and
# four default tools leave a small model's context for the code, and it talks to the
# llama.cpp router natively (features/ai/llama-server listens on 127.0.0.1:9931, Pi's
# default). Package only: the owner configures Pi (~/.pi/agent) by hand.
#
# Pi asks for no approval before tool calls (docs/security.md upstream): it acts with the
# full permissions of the user running it.
{pkgs, ...}: {
  environment.systemPackages = [pkgs.pi-coding-agent];
}
