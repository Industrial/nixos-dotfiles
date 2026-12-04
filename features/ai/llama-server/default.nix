# Local LLM on the GPU: llama.cpp's router server as a user service.
#
# Goal (owner, 2026-12-03): use the GPU fully, leave system RAM to the rest of the desktop.
#
#   - Every layer on the GPU (n-gpu-layers 999, fit off): llama.cpp puts no layer on the CPU.
#   - It must also FIT next to the desktop, or amdgpu moves the overflow into system RAM
#     (GTT) behind llama.cpp's back. Measured 2026-12-03: the desktop holds ~6 GB of the
#     16 GB; Inkling 2 Mini (11.7 GB) at 64K context filled VRAM and pushed 7.3 GB into GTT,
#     at 26 tok/s. So model + context cache + compute buffers must stay under ~10 GB.
#   - load-mode dio: weights are read with direct I/O, not mmap'd, so they never sit in the
#     page cache charged to this unit (it was ~5 GB with mmap). RAM is capped by the unit
#     (MemoryMax), and the prompt cache in RAM is limited to cache-ram MiB.
#   - Idle sleep: after sleep-idle-seconds without a request, the model and its KV cache
#     leave VRAM (the GPU is free for games again); the next request reloads it.
#
# The model (owner's pick via llmfit, 2026-12-04): DeepSeek-R1-0528-Qwen3-8B "heretic"
# (saidutta69/DeepSeek-R1-Qwen3-8B-heretic, MIT): the R1 distill of Qwen3-8B with refusals
# removed by abliteration, standard `qwen3` architecture. Q5_K_M (5.9 GB) at 32K context
# with an 8-bit KV cache (Qwen3-8B: 36 layers x 8 KV heads x 128 = ~73 KB/token at q8_0,
# ~2.4 GB at 32K) is ~9 GB with buffers. The GGUF is a fixed-output store path pinned to
# the Hugging Face revision and its LFS sha256. Sampling is DeepSeek's recommendation for
# the R1 distills (temperature 0.6, top-p 0.95). Quantized V cache needs flash attention.
#
# Router mode (no model on the command line) on 127.0.0.1:9931, the address Pi's built-in
# llama.cpp provider uses by default. Models come from the preset INI below.
#
# The engine is Unsloth's llama.cpp build (./package.nix), chosen for Inkling 2 Mini's
# `inkling2` architecture; qwen3 needs nothing beyond upstream.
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
  modelName = "deepseek-r1-qwen3-8b-heretic";

  model = pkgs.fetchurl {
    name = "DeepSeek-R1-Qwen3-8B-heretic-Q5_K_M.gguf";
    url = "https://huggingface.co/saidutta69/DeepSeek-R1-Qwen3-8B-heretic/resolve/92b2f201e07c9dfdcf14cc8df41c9ec8f21044d9/DeepSeek-R1-Qwen3-8B-heretic-Q5_K_M.gguf";
    # Hugging Face LFS sha256 at that revision:
    # 12d62a8d06d536dd2117b6d2fc4bdbb7db327cb076822ae42918d7cad805180d (5,851,111,424 bytes)
    hash = "sha256-EtYqjQbVNt0hF7bS/Evbt9syfLB2girkKRjXytgFGA0=";
  };

  presets = pkgs.writeText "llama-server-presets.ini" ''
    version = 1

    [*]
    n-gpu-layers = 999
    fit = off
    flash-attn = on
    jinja = true
    parallel = 1
    cache-ram = 2048
    load-mode = dio

    [${modelName}]
    model = ${model}
    c = 32768
    cache-type-k = q8_0
    cache-type-v = q8_0
    temp = 0.6
    top-p = 0.95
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
