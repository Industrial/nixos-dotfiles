# llama.cpp, Unsloth's "mix" build, prebuilt for Linux x64 + Vulkan.
#
# Why this build and not nixpkgs' llama-cpp-vulkan: upstream llama.cpp (nixpkgs has
# v1.0.0, 2026-11-13) cannot load Inkling 2 Mini, whose `inkling2` architecture only
# exists in Unsloth's merged release builds. Their tagged source does not contain it
# either: the release workflow merges a PR set at build time (scripts/unsloth/*merge*),
# so the published archive is the artifact to pin, not the tag. b12757-mix-ef2df21 is
# the build SimplexAI's Linger validated Inkling 2 Mini on (its engines manifest).
#
# Vulkan rather than ROCm (also published, gfx103X): RDNA2 runs on the Mesa RADV driver
# the desktop already has, with a 33 MB archive instead of 249 MB plus a ROCm stack.
#
# The archive is flat: binaries and their libggml-*/libllama* libraries side by side with
# RUNPATH $ORIGIN, and the CPU backends chosen at runtime (libggml-cpu-zen4.so on a
# 7950X). autoPatchelfHook resolves the rest from nixpkgs: the GCC runtime (libstdc++,
# libgcc_s, libgomp), OpenSSL 3 and the Vulkan loader.
#
# Bump: take the linux-x64-vulkan asset's digest from the release API
#   gh api repos/unslothai/llama.cpp/releases/tags/<tag> --jq '.assets[]|select(.name|test("linux-x64-vulkan"))|.digest'
# and convert with `nix hash convert --hash-algo sha256 --to sri <hex>`.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  openssl,
  vulkan-loader,
}: let
  tag = "b12757-mix-ef2df21";
in
  stdenv.mkDerivation {
    pname = "llama-cpp-unsloth-vulkan";
    version = tag;

    src = fetchurl {
      url = "https://github.com/unslothai/llama.cpp/releases/download/${tag}/app-${tag}-linux-x64-vulkan.tar.gz";
      # Release API digest: sha256:2772b12fbe5e1046337fe2f7b85b55edcaa3c62ece394e78656b14e06e2dbbd5
      hash = "sha256-J3KxL75eEEYzf+L3uFtV7cqjxi7OOU54ZWsU4G4tu9U=";
    };
    sourceRoot = ".";

    nativeBuildInputs = [autoPatchelfHook];
    buildInputs = [stdenv.cc.cc.lib openssl vulkan-loader];

    dontConfigure = true;
    dontBuild = true;

    installPhase = ''
      runHook preInstall
      mkdir -p $out/libexec/llama.cpp $out/bin
      cp -a . $out/libexec/llama.cpp/
      rm -f $out/libexec/llama.cpp/env-vars
      for b in llama-server llama-cli llama-bench; do
        ln -s ../libexec/llama.cpp/$b $out/bin/$b
      done
      runHook postInstall
    '';

    meta = {
      description = "llama.cpp (Unsloth mix build) for Linux x64 with the Vulkan backend";
      homepage = "https://github.com/unslothai/llama.cpp";
      license = lib.licenses.mit;
      sourceProvenance = [lib.sourceTypes.binaryNativeCode];
      platforms = ["x86_64-linux"];
      mainProgram = "llama-server";
    };
  }
