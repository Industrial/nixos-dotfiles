# Linger — local-first personal agent desktop app (Beta).
# https://github.com/simplexai-labs/linger · docs: https://docs.heylinger.com/
#
# Packages the official prebuilt Linux release (Electron), not a source build: the
# repo is a pnpm + Go monorepo (web, teamhub, node-services, relay, voice, ...), and
# the desktop tarball is upstream's supported single-machine install.
#
# The app is an Electron shell that, on first run, unpacks and starts its own native
# runtime under the user's data dir: postgres+pgvector, livekit/ffmpeg, a bundled
# node, the teamhub server, and the local-model kit. Those are generic-linux binaries
# (postgres: libc + $ORIGIN rpath; node: libstdc++/libatomic; teamhub and the computer
# daemon: static), so the whole app runs inside buildFHSEnv with the AppImage library
# set (Electron's gtk/nss/alsa/gbm/...) rather than being patchelf'd. Children inherit
# the FHS namespace, so whatever the app extracts at runtime finds /lib64/ld-linux too.
#
# Bump: set `version`, take the linux-x64 line of the release's SHA256SUMS.txt and
#   nix hash convert --hash-algo sha256 --to sri <hex>
# Release assets: https://github.com/simplexai-labs/linger/releases
{
  pkgs,
  lib,
  ...
}: let
  version = "0.1.14";

  src = pkgs.fetchurl {
    url = "https://github.com/simplexai-labs/linger/releases/download/desktop-v${version}/Linger-${version}-linux-x64.tar.gz";
    # SHA256SUMS.txt: 2e767029cc6e8a0fe20ced082d99f8c89525a1b210970a67211797910677a855
    hash = "sha256-LnZwKcxuig/iDO0ILZn4yJUlobIQlwpnIReXkQZ3qFU=";
  };

  meta = {
    description = "Linger — open-source personal agent that runs local models on your PC (desktop beta)";
    homepage = "https://github.com/simplexai-labs/linger";
    # Linger Open Source License: Apache-2.0 plus hosted-service and branding conditions.
    license = lib.licenses.unfree;
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
    platforms = ["x86_64-linux"];
    mainProgram = "linger";
  };

  # The release tree, untouched: no strip or patchelf, the FHS env supplies the loader.
  unwrapped = pkgs.stdenvNoCC.mkDerivation {
    pname = "linger-unwrapped";
    inherit version src meta;
    dontConfigure = true;
    dontBuild = true;
    dontFixup = true;
    installPhase = ''
      runHook preInstall
      mkdir -p $out/lib
      cp -a . $out/lib/linger
      runHook postInstall
    '';
  };

  desktopItem = pkgs.makeDesktopItem {
    name = "linger";
    desktopName = "Linger";
    comment = "Personal agent with local models";
    exec = "linger %U";
    icon = "linger";
    categories = ["Utility" "Office"];
    startupWMClass = "Linger";
  };

  linger = pkgs.buildFHSEnv (pkgs.appimageTools.defaultFhsEnvArgs
    // {
      pname = "linger";
      inherit version meta;
      runScript = "${unwrapped}/lib/linger/linger";
      passthru = {inherit unwrapped src;};
      extraInstallCommands = ''
        install -Dm644 ${desktopItem}/share/applications/linger.desktop $out/share/applications/linger.desktop
        install -Dm644 ${unwrapped}/lib/linger/resources/icon.png $out/share/icons/hicolor/512x512/apps/linger.png
      '';
    });
in {
  environment.systemPackages = lib.mkIf (pkgs.stdenv.hostPlatform.system == "x86_64-linux") [linger];
}
