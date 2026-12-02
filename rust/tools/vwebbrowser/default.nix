# vwebbrowser as a Nix package (buildRustPackage, dependencies vendored from
# the checked-in Cargo.lock). build.rs compiles src/*.vlt with Voltaic as a
# library, so no voltaic binary is needed here.
#
# The system libraries follow nixpkgs' epiphany (pkgs/by-name/ep/epiphany),
# the reference WebKitGTK 6.0 browser: glib-networking for TLS, GStreamer
# base/good/bad/libav for HTML5 audio and video. wrapGAppsHook4 puts the GIO
# modules, the GStreamer plugin path and the GSettings schemas in the
# wrapper's environment.
{
  lib,
  rustPlatform,
  pkg-config,
  wrapGAppsHook4,
  webkitgtk_6_0,
  gtk4,
  glib,
  glib-networking,
  libsoup_3,
  gst_all_1,
  fetchurl,
  fetchFromGitHub,
  runCommand,
  nodejs,
  hunspellDicts,
  # Spell checking (spell_check / spell_languages, src/settings.vlt): WebKit
  # checks through enchant, whose hunspell provider reads
  # $XDG_DATA_DIRS/hunspell/<lang>.{aff,dic}. The wrapper appends each
  # dictionary's share/ there, so they come with the package (nothing is
  # fetched at run time). Others: `.override { spellDictionaries = [...]; }`,
  # or a dictionary in ~/.config/enchant/hunspell; spell_languages picks.
  spellDictionaries ? [hunspellDicts.en_US],
}: let
  # Ad and tracker blocking (src/blocker.vlt): EasyList and EasyPrivacy,
  # pinned to one commit of the lists' published branch, converted to WebKit
  # content-blocker JSON at build time. Nothing is fetched at run time. To
  # update: a newer gh-pages commit of easylist/easylist, and its hashes.
  listsRev = "17264acfa8ccd8161b9653ec529da59db6c7ad81"; # 2026-11-28, version 202611281841
  filterList = name: hash:
    fetchurl {
      name = "${name}-${builtins.substring 0 8 listsRev}.txt";
      url = "https://raw.githubusercontent.com/easylist/easylist/${listsRev}/${name}.txt";
      inherit hash;
    };
  filterLists = {
    easylist = filterList "easylist" "sha256-GUNKBAkN8TbtgUvoqyyy/wsrSynqlmeOvDhzi4qLSy4=";
    easyprivacy = filterList "easyprivacy" "sha256-Bo9x6sNCSisGN6stFM2mLkHCw8DCPZbXGCq6NwWhxPA=";
  };

  # uBlock Origin's own lists (#565): "uBlock filters", its quick fixes,
  # unbreak and privacy lists, from the uAssets repository at one commit.
  # They carry what defeats YouTube's ads (json-prune / set on the player
  # response, the trusted-* response rewrites); EasyList has next to none.
  # Their `!#include`s (filters.txt pulls in filters-2020..2026.txt and
  # more) are expanded here, one level, as uBlock Origin does; `!#if`
  # sections are evaluated by the browser (blocker.vlt `preprocessed`).
  # They are uBlock Origin's trusted lists, and only they may call its
  # trusted scriptlets (cosmetic.vlt: filters/cosmetic/trusted). uAssets is
  # GPL-3.0, like this crate. Nothing is fetched at run time.
  #
  # The pin is the root flake's `vwebbrowser-uassets` input, read from
  # flake.lock (a commit and its NAR hash), so vbump's weekly per-input PR
  # (.github/workflows/vbump.yml) keeps it fresh, built and gated by CI like
  # every other input. Bump by hand: `nix flake update vwebbrowser-uassets`.
  uassetsLock = let
    lock = builtins.fromJSON (builtins.readFile ../../../flake.lock);
  in
    lock.nodes.${lock.nodes.root.inputs.vwebbrowser-uassets}.locked;
  uassets = fetchFromGitHub {
    inherit (uassetsLock) owner repo rev;
    hash = uassetsLock.narHash;
  };
  uassetsNames = ["filters" "quick-fixes" "unbreak" "privacy"];
  # The four lists, `!#include`s expanded (uassets-lists.sh, shared with the
  # Flatpak manifest).
  uassetsLists = runCommand "vwebbrowser-uassets-${builtins.substring 0 8 uassets.rev}" {} ''
    bash ${./uassets-lists.sh} ${uassets} $out
  '';
  trustedLists = lib.genAttrs (map (n: "ublock-${n}") uassetsNames) (name: "${uassetsLists}/${name}.txt");

  # Scriptlets (`##+js(...)`, src/cosmetic.vlt): uBlock Origin's builtin
  # scriptlets at a release tag, converted to adblock resources at build time
  # by scriptlets.mjs (as Brave's packager does). Nothing is fetched at run
  # time. uBlock Origin is GPL-3.0, as is this crate (GPL-3.0-or-later): the
  # resources are injected into pages, not linked into the program. To update:
  # a newer gorhill/uBlock tag and its hash.
  ublock = fetchFromGitHub {
    owner = "gorhill";
    repo = "uBlock";
    tag = "1.77.4"; # 2026-11-27
    hash = "sha256-Hwb8zOJGt6E0P+8K9X0sV10zmPnESEMoarUwc1HVRvk=";
  };
  scriptletResources = runCommand "vwebbrowser-scriptlets-${ublock.tag}" {nativeBuildInputs = [nodejs];} ''
    node ${./scriptlets.mjs} ${ublock} $out
  '';

  # Reader view (src/reader.vlt): Mozilla Readability.js (Apache-2.0),
  # vendored byte for byte in src/readability/ and embedded with include_str!:
  # nothing is fetched at run time. Pinned to an upstream tag; default.assay.nix
  # checks the files against these hashes. To update: copy Readability.js and
  # Readability-readerable.js from a newer tag of github.com/mozilla/readability,
  # then the version and the hashes here.
  readability = {
    version = "0.6.0";
    sha256 = {
      "Readability.js" = "34dcab3d0832d0019f02990eed6b6124e029e8c32b9f0c6f2550544ff8dff174";
      "Readability-readerable.js" = "a98d28805804c1986ceed470678a3f409f150ee7f1d227f8c8239c005d21de65";
    };
  };
in
  rustPlatform.buildRustPackage {
    pname = "vwebbrowser";
    version = "0.5.0";

    src = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [
        ./Cargo.toml
        ./Cargo.lock
        ./build.rs
        ./src
        # Embedded by src/state.vlt (include_str!).
        ./migrations
        # Checked against src/keymap.vlt by a test in src/gtk_edge.rs.
        ./README.md
        # Read by src/import.vlt's tests (fixture browser profiles).
        ./tests/fixtures/import
      ];
    };

    cargoLock.lockFile = ./Cargo.lock;

    # sqlx-sqlite (src/state.vlt) builds its bundled SQLite. nixpkgs'
    # cargoUseSystemLibs hook would have libsqlite3-sys link a system libsqlite3
    # that is not in the build inputs (`ld: cannot find -lsqlite3`, #170); build
    # the vendored sources instead, as vmon does. CI (ci-inputs) needs no sqlite
    # either way.
    dontCargoUseSystemLibs = true;

    nativeBuildInputs = [
      pkg-config
      wrapGAppsHook4
    ];

    buildInputs = [
      webkitgtk_6_0
      gtk4
      glib
      glib-networking
      libsoup_3
      gst_all_1.gstreamer
      gst_all_1.gst-plugins-base
      gst_all_1.gst-plugins-good
      gst_all_1.gst-plugins-bad
      gst_all_1.gst-libav
    ];

    # The tests are the Voltaic `test` blocks: run_test with a fake window, no
    # display and no gtk::init.

    # The lists as content-blocker JSON, in the package. The browser compiles
    # each one once into its cache and reuses it; the wrapper points it at
    # them unless VWEBBROWSER_FILTER_DIR is set (empty: no blocking).
    postInstall = ''
      $out/bin/vwebbrowser-filtergen $out/share/vwebbrowser/filters \
        ${lib.concatStringsSep " " (lib.mapAttrsToList (name: list: "${name}=${list}") (filterLists // trustedLists))}
      # The raw lists and the scriptlets, for the engine the browser loads once
      # at start (src/cosmetic.vlt): its scriptlets and procedural filters.
      # uBlock Origin's own lists go in trusted/, and only they.
      mkdir -p $out/share/vwebbrowser/filters/cosmetic/trusted
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: list: "cp ${list} $out/share/vwebbrowser/filters/cosmetic/${name}.txt") filterLists)}
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: list: "cp ${list} $out/share/vwebbrowser/filters/cosmetic/trusted/${name}.txt") trustedLists)}
      cp ${scriptletResources} $out/share/vwebbrowser/filters/cosmetic/scriptlets.json
    '';
    preFixup = ''
      gappsWrapperArgs+=(--set-default VWEBBROWSER_FILTER_DIR "$out/share/vwebbrowser/filters")
      gappsWrapperArgs+=(--suffix XDG_DATA_DIRS : ${lib.makeSearchPath "share" spellDictionaries})
    '';

    passthru = {inherit filterLists uassets uassetsLists trustedLists ublock scriptletResources spellDictionaries readability;};

    meta = {
      description = "A minimal WebKitGTK browser on Voltaic + id_effect";
      # GPL-3.0-or-later (LICENSE), with uBlock Origin's GPL-3.0 scriptlets and
      # Mozilla Readability.js (Apache-2.0, src/readability/LICENSE.md) bundled.
      license = [lib.licenses.gpl3Plus lib.licenses.asl20];
      mainProgram = "vwebbrowser";
      platforms = lib.platforms.linux;
    };
  }
