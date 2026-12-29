# Colocated suite for features/network/vwebbrowser: the package it installs
# (Industrial/id_vwebbrowser's nix/package.nix, through lib/id-v.nix), its desktop
# entry, and the search engine it is configured with, with SearXNG on and off.
let
  assay = import ./../../../common/assay/default.nix;
  nixos = import ./../../../common/assay/nixos.nix;
  inherit (nixos) lib;

  # Stubbed pkgs: which package file the feature calls, and with what.
  stub = {
    callPackage = path: args: {inherit path args;};
    makeDesktopItem = args: {desktopItem = args;};
    formats.toml = _: {generate = name: value: {inherit name value;};};
  };
  stubbed =
    (import ./default.nix {
      pkgs = stub;
      config = {};
      inherit lib;
    }).config.environment.systemPackages;
  crates = builtins.filter (p: p ? path) stubbed;

  # The real module, evaluated: alone (searx off), and next to the real searx feature with
  # the switch its feature wrapper declares turned on.
  without = nixos.eval {modules = [./default.nix];};
  withSearx = nixos.eval {
    modules = [
      ./default.nix
      ../searx/default.nix
      {options.features.network.searx.enable = lib.mkOption {default = true;};}
    ];
  };

  withGeolocation = nixos.eval {modules = [./default.nix {features.network.vwebbrowser.geolocation = true;}];};
  withoutPrivacy = nixos.eval {
    modules = [
      ./default.nix
      {
        features.network.vwebbrowser = {
          httpsOnly = false;
          clearOnExit = false;
        };
      }
    ];
  };

  asDefault = nixos.eval {modules = [./default.nix {features.network.vwebbrowser.default = true;}];};
  userScript = cfg: {
    # The option's apply merges every entry into one script.
    text = cfg.system.userActivationScripts.script;
    inherit (lib) hasInfix;
  };

  browsers = cfg: builtins.filter (p: (p.pname or "") == "vwebbrowser") cfg.environment.systemPackages;
  desktopFiles = cfg: builtins.filter (p: lib.getName p == "io.github.Industrial.vwebbrowser.desktop") cfg.environment.systemPackages;
  # Read from the derivations' attributes, not their outputs: no import-from-derivation.
  # formats.toml's generate keeps the attrset as `value`; writeTextFile keeps `text`.
  generated = cfg: cfg.environment.etc."xdg/vwebbrowser/config.toml".source.value;
  desktopLines = lib.splitString "\n" (builtins.head (desktopFiles without)).text;
  hasLine = l: builtins.elem l desktopLines;
in
  assay.suite "network-vwebbrowser" {
    installsTheCrate = assay.eq (map (p: p.path) crates) ["${nixos.flakeInputs.id_vwebbrowser.outPath}/nix/package.nix"];
    noOverrides = assay.eq (map (p: p.args) crates) [{}];
    # Security keys (#819) ride on systemd's own udev rules (fido_id, uaccess), which
    # every host has: the feature adds no hidraw rule of its own.
    keysRideOnSystemdsRules =
      assay.eq [(builtins.any (p: lib.getName p == "systemd") without.services.udev.packages) (lib.hasInfix "hidraw" without.services.udev.extraRules)] [true false];

    inSystemPackages = assay.eq (builtins.length (browsers without)) 1;
    providesTheBinary = assay.eq (map (p: p.meta.mainProgram) (browsers without)) ["vwebbrowser"];

    # The desktop entry: installed, launching the binary with the URL, offered for web links.
    desktopItemInstalled = assay.eq (builtins.length (desktopFiles without)) 1;
    desktopItemExec = assay.eq (hasLine "Exec=vwebbrowser %u") true;
    # Named after the app id (src/gtk_edge.rs APP_ID), which is also the window's class.
    desktopItemWMClass = assay.eq (hasLine "StartupWMClass=io.github.Industrial.vwebbrowser") true;
    desktopItemName = assay.eq (hasLine "Name=vwebbrowser") true;
    desktopItemCategories = assay.eq (hasLine "Categories=Network;WebBrowser") true;
    desktopItemMimeTypes = assay.eq (hasLine "MimeType=text/html;application/xhtml+xml;x-scheme-handler/http;x-scheme-handler/https") true;

    # User ruling R2: the local SearXNG when the searx feature is on, on its own port.
    searxTemplate = assay.eq (generated withSearx).search_template "http://localhost:4001/search?q={query}";
    searxPortFollowsTheService =
      assay.eq (generated withSearx).search_template
      "http://localhost:${toString withSearx.services.searx.settings.server.port}/search?q={query}";
    duckDuckGoWithoutSearx = assay.eq (removeAttrs (generated without) ["search_engines"]) {
      search_template = "https://duckduckgo.com/?q={query}";
      https_only = true;
      clear_on_exit = true;
    };

    # #635: keywords. SearXNG (sx, the default's own template) only with searx; ddg and wp always.
    keywordsWithSearx = assay.eq (map (e: e.keyword) (generated withSearx).search_engines) ["sx" "ddg" "wp"];
    keywordsWithoutSearx = assay.eq (map (e: e.keyword) (generated without).search_engines) ["ddg" "wp"];
    searxEngineIsTheDefaultTemplate =
      assay.eq (builtins.head (generated withSearx).search_engines).template
      (generated withSearx).search_template;
    everyEngineHasTheQuery =
      assay.eq (builtins.all (e: lib.hasInfix "{query}" e.template) ((generated withSearx).search_engines ++ (generated without).search_engines)) true;

    # #488: HTTPS-only and clear-on-exit are on by default; the host may switch them off.
    privacyOffWhenAsked = assay.eq (with generated withoutPrivacy; [https_only clear_on_exit]) [false false];

    # The default browser (#492). Off unless the host asks: the mime defaults, BROWSER and
    # /etc stay the baseline, and the user script only removes its own link.
    defaultOffUnlessAsked = assay.eq [without.features.network.vwebbrowser.default withSearx.features.network.vwebbrowser.default] [false false];
    offNoMimeDefaults = assay.eq without.xdg.mime.defaultApplications nixos.baseline.xdg.mime.defaultApplications;
    offNoMimeDefaultsWithSearx = assay.eq withSearx.xdg.mime.defaultApplications nixos.baseline.xdg.mime.defaultApplications;
    offNoBrowserVariable = assay.eq (without.environment.sessionVariables ? BROWSER) false;
    offNoUserList = assay.eq (without.environment.etc ? "xdg/vwebbrowser/mimeapps.list") false;
    offRemovesOnlyItsLink = assay.eq (with userScript without; [(hasInfix "ln -s" text) (hasInfix "= /etc/xdg/vwebbrowser/mimeapps.list ]; then rm \"$link\"" text)]) [false true];
    # On: html, xhtml and http(s) to io.github.Industrial.vwebbrowser.desktop, system-wide and per user.
    onMimeDefaults = assay.eq asDefault.xdg.mime.defaultApplications {
      "text/html" = "io.github.Industrial.vwebbrowser.desktop";
      "application/xhtml+xml" = "io.github.Industrial.vwebbrowser.desktop";
      "x-scheme-handler/http" = "io.github.Industrial.vwebbrowser.desktop";
      "x-scheme-handler/https" = "io.github.Industrial.vwebbrowser.desktop";
    };
    onBrowserVariable = assay.eq asDefault.environment.sessionVariables.BROWSER "vwebbrowser";
    onUserList =
      assay.eq asDefault.environment.etc."xdg/vwebbrowser/mimeapps.list".text
      "[Default Applications]\ntext/html=io.github.Industrial.vwebbrowser.desktop\napplication/xhtml+xml=io.github.Industrial.vwebbrowser.desktop\nx-scheme-handler/http=io.github.Industrial.vwebbrowser.desktop\nx-scheme-handler/https=io.github.Industrial.vwebbrowser.desktop\n";
    onLinksPerDesktop = assay.eq (with userScript asDefault; [(hasInfix "for d in gnome hyprland" text) (hasInfix "ln -s /etc/xdg/vwebbrowser/mimeapps.list \"$link\"" text) (hasInfix "rm \"$link\"" text)]) [true true false];
    # Never librewolf: the rollback is the user's own choice, not a module's.
    noModuleNamesLibrewolf = assay.eq (lib.any (lib.hasInfix "librewolf") (builtins.attrValues asDefault.xdg.mime.defaultApplications)) false;

    # Location for pages: GeoClue only when the host asks for it.
    noGeoclueByDefault = assay.eq without.services.geoclue2.enable false;
    geoclueWhenAsked = assay.eq withGeolocation.services.geoclue2.enable true;
  }
