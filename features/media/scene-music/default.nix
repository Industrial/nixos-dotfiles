# `scene-music`: a local copy of scene.org's music archive, and a player for it.
#
#   scene-music sync                    # everything under /music (512G as of Dec 2026)
#   scene-music sync groups/kosmic      # one subdirectory
#   scene-music sync -- --bwlimit=5m    # anything after -- goes to rsync
#   scene-music play                    # shuffle the whole copy
#   scene-music play artists/skaven     # shuffle one subdirectory
#   scene-music play -- --shuffle=no    # anything after -- goes to mpv
#   scene-music dir                     # where the copy lives
#
# sync is rsync, the way scene.org's FAQ asks for the archive to be copied
# (https://files.scene.org/faq/, "Mirrors"), not a crawl of the HTML file browser. It is
# incremental: a second run transfers only what changed, and an interrupted one resumes.
#
# It reads from ftp.no.scene.org, one of the mirrors that FAQ lists, not from scene.org's
# own daemon. Measured from drakkar on 2026-12-15 with one 114M file: 30 MB/s from the
# Norwegian mirror, 8 MB/s from the Polish one, 0.3 to 0.5 MB/s from rsync.scene.org, which
# makes the whole section five hours or three weeks. The mirror's tree had the master's
# timestamps that day. `features.media.scene-music.source` ($SCENE_MUSIC_SOURCE for one run)
# names another; the master is `rsync.scene.org::ftp/music`.
#
# Unlike a public mirror it does not pass --delete, so a file scene.org removes stays here;
# `scene-music sync -- --delete` makes it an exact mirror.
#
# play is mpv in the terminal. Most of the archive is tracker modules (.mod, .xm, .it, .s3m)
# packed one per .zip beside a .diz and an .nfo. mpv reads into archives and plays modules
# through libopenmpt, but it picks files out of directories and archives by extension, and
# its audio list knows no module format: `moduleExts` adds them. Without it every zip is an
# "Empty playlist".
#
# Not played: the Amiga releases packed as .lha/.lzh (884 of 72k files, Dec 2026; mpv opens
# only zip, rar and 7z) and the few .sid tunes (ffmpeg has no SID player). They are still
# synced.
#
# The copy lives in `features.media.scene-music.dir` ($SCENE_MUSIC_DIR overrides it for one
# run). The default is on /data: /home has no room for it.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.features.media.scene-music;

  # -rult is the FAQ's flag set (-v left out for the progress line). --safe-links drops the
  # symlinks that point outside the tree; the ones inside it (groups/lego -> ../artists/...)
  # are kept as links. --partial keeps a half-transferred file for the next run.
  rsyncFlags = ["-rult" "--safe-links" "--partial" "--human-readable" "--info=progress2,stats1"];

  # The module formats libopenmpt plays. Most sit inside the zips, so the archive's own
  # listing does not say which ones occur.
  moduleExts = ["mod" "s3m" "xm" "it" "mptm" "stm" "mtm" "669" "ult" "far" "med" "okt" "ptm" "amf" "dbm" "dmf" "dsm" "imf" "mdl" "mt2" "psm" "umx" "mo3"];

  mpvFlags = [
    "--no-video"
    "--shuffle"
    "--directory-mode=recursive"
    "--directory-filter-types=audio,archive"
    "--audio-exts-add=${lib.concatStringsSep "," moduleExts}"
  ];

  scene-music =
    (pkgs.writeShellApplication {
      name = "scene-music";
      runtimeInputs = [pkgs.rsync pkgs.mpv pkgs.coreutils];
      text = ''
        dir="''${SCENE_MUSIC_DIR:-${lib.escapeShellArg cfg.dir}}"
        source="''${SCENE_MUSIC_SOURCE:-${lib.escapeShellArg cfg.source}}"
        source="''${source%/}"

        usage() {
          echo "usage: scene-music sync [SUBDIR] [-- RSYNC-ARGS...]" >&2
          echo "       scene-music play [SUBDIR|PATH] [-- MPV-ARGS...]" >&2
          echo "       scene-music dir" >&2
          echo "Copies scene.org's music archive to $dir and plays it." >&2
          exit 2
        }

        [ "$#" -gt 0 ] || usage
        cmd="$1"
        shift

        # The optional first argument, then an optional -- before the tool's own arguments.
        arg=""
        if [ "$#" -gt 0 ] && [ "$1" != "--" ]; then
          arg="''${1%/}"
          shift
        fi
        if [ "$#" -gt 0 ] && [ "$1" = "--" ]; then
          shift
        fi

        case "$cmd" in
          sync)
            case "/$arg/" in
              //?* | */../*)
                echo "scene-music: SUBDIR is relative to the archive's music/ (e.g. groups/kosmic), got: $arg" >&2
                exit 2
                ;;
            esac
            mkdir -p "$dir/$arg"
            echo "scene-music: $source/$arg -> $dir/$arg" >&2
            exec rsync ${lib.escapeShellArgs rsyncFlags} "$@" "$source/''${arg:+$arg/}" "$dir/''${arg:+$arg/}"
            ;;
          play)
            target="$dir"
            if [ -n "$arg" ]; then
              if [ -e "$arg" ]; then target="$arg"; else target="$dir/$arg"; fi
            fi
            if [ ! -e "$target" ]; then
              echo "scene-music: nothing at $target; run 'scene-music sync' first" >&2
              exit 1
            fi
            exec mpv ${lib.escapeShellArgs mpvFlags} "$@" "$target"
            ;;
          dir)
            echo "$dir"
            ;;
          *)
            usage
            ;;
        esac
      '';
    })
    .overrideAttrs (old: {
      passthru = (old.passthru or {}) // {inherit rsyncFlags moduleExts mpvFlags;};
    });
in {
  options.features.media.scene-music = {
    dir = lib.mkOption {
      type = lib.types.path;
      default = "/data/Music/scene.org";
      description = "Where `scene-music sync` keeps the copy of scene.org's music archive, and where `scene-music play` looks for it.";
    };
    source = lib.mkOption {
      type = lib.types.str;
      default = "rsync://ftp.no.scene.org/ftp/scene.org/music";
      description = "The rsync source of the archive's music/ directory: a scene.org mirror, or the master (`rsync.scene.org::ftp/music`).";
    };
  };

  config = {
    environment.systemPackages = [scene-music];
  };
}
