# Colocated suite: scene-music, the rsync copy of scene.org's music archive and its player.
#
# Claims read the module evaluated against the real NixOS option tree. The rsync and mpv
# flags are carried on the package as passthru, so they are checked as data rather than by
# reading the script's text.
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;

  cfg = nixos.eval {modules = [./default.nix];};
  moved = nixos.eval {
    modules = [
      ./default.nix
      {
        features.media.scene-music.dir = "/srv/scene";
        features.media.scene-music.source = "rsync.scene.org::ftp/music";
      }
    ];
  };
  pkgOf = c: lib.findFirst (p: (p.name or "") == "scene-music") null c.environment.systemPackages;
  pkg = pkgOf cfg;
  has = flag: builtins.elem flag pkg.rsyncFlags;
in
  assay.suite "scene-music" {
    installed = assay.eq (pkg != null) true;
    hasMainProgram = assay.eq (pkg.meta.mainProgram or null) "scene-music";

    # 512G does not fit /home; the default sits on /data and a host can move it.
    defaultDirOnData = assay.eq cfg.features.media.scene-music.dir "/data/Music/scene.org";
    dirInScript = assay.eq (lib.hasInfix "/data/Music/scene.org" pkg.text) true;
    hostCanMoveIt = assay.eq (lib.hasInfix "/srv/scene" (pkgOf moved).text) true;

    # The music section only, from the fast mirror by default, with the FAQ's flags. A host
    # can go back to the master.
    sourceIsMusicOnly = assay.eq cfg.features.media.scene-music.source "rsync://ftp.no.scene.org/ftp/scene.org/music";
    sourceInScript = assay.eq (lib.hasInfix "rsync://ftp.no.scene.org/ftp/scene.org/music" pkg.text) true;
    hostCanUseTheMaster = assay.eq (lib.hasInfix "rsync.scene.org::ftp/music" (pkgOf moved).text) true;
    faqFlags = assay.eq (has "-rult") true;
    # A personal copy, not a public mirror: nothing is deleted unless asked for.
    neverDeletesByDefault = assay.eq (lib.filter (lib.hasPrefix "--delete") pkg.rsyncFlags) [];
    # No link may lead out of the copy.
    safeLinks = assay.eq (has "--safe-links") true;

    # mpv picks files by extension and knows no module format on its own.
    modulesArePlayable = assay.eq (lib.all (e: builtins.elem e pkg.moduleExts) ["mod" "xm" "it" "s3m"]) true;
    extsReachMpv = assay.eq (lib.any (lib.hasPrefix "--audio-exts-add=mod,") pkg.mpvFlags) true;
    # Archives are opened, and their .jpg/.m3u entries are not queued.
    filtersToAudioAndArchives = assay.eq (builtins.elem "--directory-filter-types=audio,archive" pkg.mpvFlags) true;
  }
