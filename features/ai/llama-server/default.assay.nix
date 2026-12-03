# Assay: the local LLM user service (llama.cpp router + Inkling 2 Mini on the GPU).
#
# Claims read the evaluated NixOS config: the unit's command line (router mode on Pi's
# default port, the preset file, one model, idle sleep), its RAM cap, and the pinned
# archive. The GPU-only settings (n-gpu-layers 999, fit off) live in the preset, a store
# file built from default.nix; reading it back here would need a build during evaluation,
# so the suite checks only that the unit points at it.
let
  assay = import ../../../common/assay/default.nix;
  nixos = import ../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  cfg = nixos.eval {modules = [./default.nix];};
  unit = cfg.systemd.user.services.llama-server;
  exec = unit.serviceConfig.ExecStart;
  presetPath = builtins.head (builtins.match ".*--models-preset ([^ ]+).*" exec);
  pkg = lib.findFirst (p: lib.getName p == "llama-cpp-unsloth-vulkan") null cfg.environment.systemPackages;
in
  assay.suite "llama-server" {
    installsTheServer = assay.eq (pkg != null) true;
    pinsTheUnslothVulkanBuild =
      assay.eq pkg.src.url
      "https://github.com/unslothai/llama.cpp/releases/download/b12757-mix-ef2df21/app-b12757-mix-ef2df21-linux-x64-vulkan.tar.gz";
    pinsTheArchiveHash = assay.eq pkg.src.outputHash "sha256-J3KxL75eEEYzf+L3uFtV7cqjxi7OOU54ZWsU4G4tu9U=";

    startsWithTheSession = assay.eq unit.wantedBy ["default.target"];
    routerModeNoModelFlag = assay.eq (lib.hasInfix " -m " exec || lib.hasInfix "--model " exec) false;
    loopbackOnly = assay.eq (lib.hasInfix "--host 127.0.0.1" exec) true;
    onPisDefaultPort = assay.eq (lib.hasInfix "--port 9931" exec) true;
    oneModelAtATime = assay.eq (lib.hasInfix "--models-max 1" exec) true;
    sleepsWhenIdle = assay.eq (lib.hasInfix "--sleep-idle-seconds 600" exec) true;
    ramIsCapped = assay.eq unit.serviceConfig.MemoryMax "6G";
    presetIsAStoreFile = assay.eq (lib.hasSuffix "-llama-server-presets.ini" presetPath) true;
  }
