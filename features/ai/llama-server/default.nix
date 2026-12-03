# Local LLM on the GPU: llama.cpp's router server with Inkling 2 Mini, as a user service.
#
# Goal (owner, 2026-12-03): use the GPU fully, leave system RAM to the rest of the desktop.
#
#   - Every layer on the GPU (n-gpu-layers 999, fit off): a model that does not fit fails
#     to load instead of quietly spilling layers into RAM.
#   - RAM is capped by the unit (MemoryMax). The model's mmap'd pages are page cache inside
#     that cgroup and are reclaimed under the cap; the prompt cache in RAM is limited to
#     cache-ram MiB.
#   - Idle sleep: after sleep-idle-seconds without a request, the model and its KV cache
#     leave VRAM (the GPU is free for games again); the next request reloads it.
#
# Router mode (no model on the command line) on 127.0.0.1:9931, the address Pi's built-in
# llama.cpp provider uses by default. Models come from the preset INI below; the GGUF is a
# fixed-output store path pinned to the Hugging Face revision and sha256 that SimplexAI's
# Linger catalog validated (unsloth/Inkling-2-Mini-GGUF, UD-IQ3_XXS, 11.7 GB: an MoE sized
# for 16 GB GPUs). Sampling is that catalog's recommendation for the model.
#
# The server needs llama.cpp with the `inkling2` architecture: ./package.nix.
#
# A user service, not a system one: the GPU is the desktop user's (render node access via
# the session), and nothing here needs root. Started at login (the router alone is small);
# `systemctl --user stop llama-server` frees everything.
#
# Probe: `curl -s 127.0.0.1:9931/health`, `curl -s 127.0.0.1:9931/models`.
# Rollback: delete `features.ai.llama-server.enable` from the host.
{pkgs, ...}: let
  llama = pkgs.callPackage ./package.nix {};

  port = 9931;
  modelName = "inkling-2-mini";

  model = pkgs.fetchurl {
    name = "Inkling-2-Mini-UD-IQ3_XXS.gguf";
    url = "https://huggingface.co/unsloth/Inkling-2-Mini-GGUF/resolve/ae9327c5fbc7333116ba32eee78bb5d2bbefae4f/Inkling-2-Mini-UD-IQ3_XXS.gguf";
    # Hugging Face x-linked-etag and Linger catalog sha256:
    # bd7ef0865adf119b5183e45e741c629bafa649769b33b5ebf689bb4bcc4690d6 (11,663,309,504 bytes)
    hash = "sha256-vX7whlrfEZtRg+RedBxim6+mSXabM7Xr9om7S8xGkNY=";
  };

  presets = pkgs.writeText "llama-server-presets.ini" ''
    version = 1

    [*]
    n-gpu-layers = 999
    fit = off
    flash-attn = auto
    jinja = true
    parallel = 1
    cache-ram = 2048

    [${modelName}]
    model = ${model}
    c = 65536
    temp = 1.0
    top-p = 1.0
    top-k = 0
    min-p = 0.0
  '';
in {
  environment.systemPackages = [llama];

  systemd.user.services.llama-server = {
    description = "llama.cpp router server (Vulkan) with local models";
    wantedBy = ["default.target"];

    environment = {
      # The Vulkan loader finds the Mesa drivers (RADV) here outside a login shell.
      XDG_DATA_DIRS = "/run/opengl-driver/share";
    };

    serviceConfig = {
      Type = "simple";
      ExecStart = builtins.concatStringsSep " " [
        "${llama}/bin/llama-server"
        "--host 127.0.0.1"
        "--port ${toString port}"
        "--models-preset ${presets}"
        "--models-max 1"
        "--sleep-idle-seconds 600"
      ];
      Restart = "on-failure";
      RestartSec = "10s";
      MemoryHigh = "5G";
      MemoryMax = "6G";
    };
  };
}
