# Colocated suite for rust/tools/vwebbrowser/default.nix: the buildRustPackage
# of the WebKitGTK browser. Evaluated, not built; Cargo.toml is parsed so the
# package is checked against the crate's own identity and pins.
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;
  pkgs = nixos.flakeInputs.nixpkgs.legacyPackages.x86_64-linux;

  pkg = pkgs.callPackage ./default.nix {};
  manifest = builtins.fromTOML (builtins.readFile ./Cargo.toml);
  lock = builtins.fromJSON (builtins.readFile ./../../../flake.lock);
  locked = input: lock.nodes.${lock.nodes.root.inputs.${input}}.locked;
  names = map lib.getName;
in
  assay.suite "vwebbrowser-package" {
    nameIsTheCrateName = assay.eq pkg.pname manifest.package.name;
    versionIsTheCrateVersion = assay.eq pkg.version manifest.package.version;
    # The release this tree is (#630 to #636; tag vwebbrowser-v0.5.0).
    releasedAs = assay.eq pkg.version "0.5.0";
    mainProgramIsVwebbrowser = assay.eq pkg.meta.mainProgram "vwebbrowser";

    # Voltaic and id_effect are pinned exactly: Voltaic's surface still moves
    # between minors, and two id_effect versions' types do not unify.
    voltaicPinnedExactly =
      assay.eq [manifest.build-dependencies.voltaic-driver manifest.build-dependencies.voltaic-diag] ["=0.3.0" "=0.3.0"];
    idEffectPinnedExactly =
      assay.eq [manifest.dependencies.id_effect manifest.dependencies.id_effect_tokio manifest.dependencies.id_effect_cli manifest.dependencies.id_effect_sql.version] ["=0.13.0" "=0.13.0" "=0.13.0" "=0.13.0"];

    # Standalone crate: its own lockfile, never a member of rust/Cargo.toml.
    isStandalone = assay.eq (manifest.workspace or null) {};
    usesBuildRustPackage = assay.eq (pkg ? cargoDeps && pkg ? cargoBuildType) true;
    vendorsFromCargoLock = assay.eq (pkg.cargoHash or null) null;

    # The wrapper is what makes WebKit work outside a dev shell: GIO modules
    # (TLS), GStreamer plugins, GSettings schemas.
    wrappedForGApps = assay.eq (builtins.elem "wrap-gapps-hook" (names pkg.nativeBuildInputs)) true;
    # Without glib-networking every https:// page fails with a TLS error.
    hasGlibNetworking = assay.eq (builtins.elem "glib-networking" (names pkg.buildInputs)) true;
    # Security keys (#819): the key library finds a key through libudev, and
    # is the USB-only one with its pure-Rust crypto, pinned exactly (it speaks
    # to the key). No NSS, no OpenSSL, no Bluetooth stack.
    hasUdev = assay.eq (builtins.any (n: lib.hasPrefix "systemd" n || n == "udev") (names pkg.buildInputs)) true;
    # A commit of upstream, never a branch: 0.6 is not on crates.io (Cargo.toml says why).
    keyLibraryPinned =
      assay.eq [(builtins.stringLength manifest.dependencies.authenticator.rev) (manifest.dependencies.authenticator ? branch) manifest.dependencies.authenticator.default-features manifest.dependencies.authenticator.features] [40 false false ["crypto_rust"]];
    # The one git source in Cargo.lock has its hash in default.nix, under the
    # version the lock names, so the build fetches nothing unpinned.
    gitSourcesHashed =
      assay.eq (builtins.attrNames pkg.passthru.cargoGitHashes)
      (map (p: "${p.name}-${p.version}") (builtins.filter (p: lib.hasPrefix "git+" (p.source or "")) (builtins.fromTOML (builtins.readFile ./Cargo.lock)).package));
    # GTK and WebKit link through pkg-config whatever the hook says; it is off
    # so libsqlite3-sys (sqlx, src/state.vlt) builds its bundled SQLite
    # instead of linking a libsqlite3 that is not in the inputs (#170).
    bundlesSqlite = assay.eq (pkg.dontCargoUseSystemLibs or false) true;
    # The migrations are embedded with include_str!: they must be in the source.
    shipsMigrations = assay.eq (builtins.pathExists "${pkg.src}/migrations/0001_site_settings.sql") true;

    # Blocking: the lists are pinned fixed-output fetches (no run-time fetch),
    # converted in the build, and the wrapper points the browser at them.
    # EasyList and EasyPrivacy (#708) come from the `vwebbrowser-easylist`
    # input's lock entry, so `nix flake update vwebbrowser-easylist` (vbump's
    # weekly PR) alone moves them: the source is that rev and narHash, and
    # both lists are files of it.
    filterListsFromTheLock = assay.eq [
      pkg.passthru.easylist.rev
      pkg.passthru.easylist.outputHash
      (lib.mapAttrsToList (name: l: l == "${pkg.passthru.easylist}/${name}.txt") pkg.passthru.filterLists)
    ] [(locked "vwebbrowser-easylist").rev (locked "vwebbrowser-easylist").narHash [true true]];
    convertsAtBuildTime = assay.eq (lib.hasInfix "vwebbrowser-filtergen $out/share/vwebbrowser/filters" pkg.postInstall) true;
    wrapperSetsFilterDir = assay.eq (lib.hasInfix "--set-default VWEBBROWSER_FILTER_DIR" pkg.preFixup) true;
    # Scriptlets and procedural filters (#523): the raw lists and uBlock
    # Origin's scriptlets, pinned (a tag and a hash), converted in the build
    # and installed beside the JSON lists, in filters/cosmetic.
    ublockIsPinned = assay.eq [pkg.passthru.ublock.tag (pkg.passthru.ublock.outputHash != "")] ["1.77.4" true];
    scriptletsBuiltFromThePin = assay.eq (lib.hasInfix (builtins.unsafeDiscardStringContext "scriptlets.mjs ${pkg.passthru.ublock}") pkg.passthru.scriptletResources.buildCommand) true;
    installsRawLists = assay.eq (lib.hasInfix "/share/vwebbrowser/filters/cosmetic/easylist.txt" pkg.postInstall) true;
    installsScriptlets = assay.eq (lib.hasInfix (builtins.unsafeDiscardStringContext "cp ${pkg.passthru.scriptletResources} $out/share/vwebbrowser/filters/cosmetic/scriptlets.json") pkg.postInstall) true;
    # uBlock Origin's own lists (#565): uAssets at one commit (a rev and a
    # hash, no run-time fetch), four lists, converted for WebKit like
    # EasyList, and installed for the engine under cosmetic/trusted, the only
    # lists allowed uBlock Origin's trusted scriptlets.
    uassetsIsPinned = assay.eq [pkg.passthru.uassets.rev pkg.passthru.uassets.outputHash] [(locked "vwebbrowser-uassets").rev (locked "vwebbrowser-uassets").narHash];
    uassetsLists = assay.eq (builtins.attrNames pkg.passthru.trustedLists) ["ublock-filters" "ublock-privacy" "ublock-quick-fixes" "ublock-unbreak"];
    uassetsConvertedForWebKit =
      assay.eq (map (n: lib.hasInfix "${n}=" pkg.postInstall) (builtins.attrNames pkg.passthru.trustedLists)) [true true true true];
    onlyUassetsAreTrusted = assay.eq [
      (lib.hasInfix "/share/vwebbrowser/filters/cosmetic/trusted/ublock-quick-fixes.txt" pkg.postInstall)
      (lib.hasInfix "cosmetic/trusted/easylist" pkg.postInstall)
      (lib.hasInfix "cosmetic/trusted/easyprivacy" pkg.postInstall)
      (builtins.any (lib.hasPrefix "ublock-") (builtins.attrNames pkg.passthru.filterLists))
    ] [true false false false];
    # Spell checking (#503): the en_US hunspell dictionary by default, on
    # XDG_DATA_DIRS where enchant's hunspell provider looks (no run-time fetch).
    shipsEnUsDictionary = assay.eq (names pkg.passthru.spellDictionaries) [(lib.getName pkgs.hunspellDicts.en_US)];
    wrapperAddsDictionaries =
      assay.eq (lib.hasInfix (builtins.unsafeDiscardStringContext "--suffix XDG_DATA_DIRS : ${pkgs.hunspellDicts.en_US}/share") pkg.preFixup) true;
    otherDictionariesByOverride =
      assay.eq (names (pkg.override {spellDictionaries = [pkgs.hunspellDicts.de_DE];}).passthru.spellDictionaries) [(lib.getName pkgs.hunspellDicts.de_DE)];

    # Relicensed GPL-3.0-or-later (owner, 2026-11-29) to ship the GPL-3.0
    # uBlock Origin scriptlets; the manifest says the same.
    # Reader view (#505): Mozilla Readability.js is bundled too (Apache-2.0,
    # compatible with GPL-3.0-or-later), and the package says so.
    licensedGpl3Plus =
      assay.eq [(map (l: l.spdxId) pkg.meta.license) manifest.package.license] [["GPL-3.0-or-later" "Apache-2.0"] "GPL-3.0-or-later"];

    # Readability.js is vendored, pinned to a tag and checked byte for byte
    # (no run-time fetch; include_str! puts it in the binary), with its licence.
    readabilityPinned = assay.eq pkg.passthru.readability.version "0.6.0";
    readabilityMatchesThePin =
      assay.eq (lib.mapAttrs (file: _: builtins.hashFile "sha256" (./src/readability + "/${file}")) pkg.passthru.readability.sha256) pkg.passthru.readability.sha256;
    readabilityInTheSource =
      assay.eq (map (f: builtins.pathExists "${pkg.src}/src/readability/${f}") ["Readability.js" "Readability-readerable.js" "LICENSE.md"]) [true true true];

    linuxOnly =
      assay.eq [(builtins.all (lib.hasSuffix "-linux") pkg.meta.platforms) (builtins.elem "x86_64-linux" pkg.meta.platforms)] [true true];
  }
