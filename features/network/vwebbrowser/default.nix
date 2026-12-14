# vwebbrowser (rust/tools/vwebbrowser): a WebKitGTK browser written in Voltaic on
# id_effect. Binary: vwebbrowser. Installed beside librewolf (features.network.firefox);
# its desktop entry offers it for web links.
#
# The default browser (#492): `features.network.vwebbrowser.default = true;` makes it the
# xdg default for text/html, application/xhtml+xml and http(s) links:
#   - /etc/xdg/mimeapps.list (xdg.mime.defaultApplications) and BROWSER=vwebbrowser, for
#     users with no choice of their own;
#   - per user, on every switch and login (system.userActivationScripts, run as the
#     user): a link ~/.config/<desktop>-mimeapps.list -> /etc/xdg/vwebbrowser/mimeapps.list
#     for GNOME and Hyprland. The desktop-specific list is read before the user's own
#     mimeapps.list (xdg mime-apps spec; GIO and xdg-mime both), so it beats a librewolf
#     pin there (drakkar's GNOME wrote one) without editing the user's file. A file of the
#     user's own at that path is left alone.
# With the option off, the same script removes that link (only when it is ours), so the
# user's own choice, librewolf on drakkar, is the default again.
#
# Its search engine is /etc/xdg/vwebbrowser/config.toml's search_template. With
# features.network.searx on, that is the local SearXNG, on the port its service
# listens on (localhost, never a hostname); otherwise DuckDuckGo.
# Search keywords (#635): the same file seeds [[search_engines]], typed as
# `<keyword> <words>` in the address bar: `sx` SearXNG (when searx is on), `ddg`
# DuckDuckGo and `wp` Wikipedia. The user's own engines (vwb:settings) are merged over
# them by keyword. Nothing is fetched from an engine until a search is entered.
#
# Location for pages (src/permissions.vlt asks first) needs GeoClue:
# `features.network.vwebbrowser.geolocation = true;` turns services.geoclue2 on. Off by
# default, so a page asking for the location gets nothing even when allowed.
#
# Security keys (WebAuthn, #819) need nothing here: systemd's own udev rules mark a
# FIDO device (60-fido-id.rules: ID_SECURITY_TOKEN) and give it to the user at the seat
# (70-uaccess.rules), which is all the browser's key library needs. This module adds no
# udev rule and no group (rust/tools/vwebbrowser/webauthn-vm-test.nix proves the ACL).
#
# Rollback: of the default, drop the host's `features.network.vwebbrowser.default` line
# (librewolf stays installed and is the default again on the next switch); of the whole
# browser, drop its `features.network.vwebbrowser.enable` line.
{
  config,
  lib,
  pkgs,
  ...
}: let
  # What the browser opens, and takes over with `default`.
  webTypes = ["text/html" "application/xhtml+xml" "x-scheme-handler/http" "x-scheme-handler/https"];
  # The app id (GApplication, Wayland app id, X11 WM class: src/gtk_edge.rs APP_ID); the
  # desktop entry is named after it so shells match the window to the entry.
  appId = "io.github.Industrial.vwebbrowser";
  desktopFile = "${appId}.desktop";
  # The desktop sessions drakkar runs (XDG_CURRENT_DESKTOP, lower-cased).
  desktops = ["gnome" "hyprland"];
  userList = "/etc/xdg/vwebbrowser/mimeapps.list";

  vwebbrowser = pkgs.callPackage ../../../rust/tools/vwebbrowser/default.nix {};

  desktopItem = pkgs.makeDesktopItem {
    name = appId;
    desktopName = "vwebbrowser";
    startupWMClass = appId;
    genericName = "Web Browser";
    comment = "Browse the web (Voltaic, WebKitGTK)";
    exec = "vwebbrowser %u";
    icon = "web-browser";
    categories = ["Network" "WebBrowser"];
    mimeTypes = webTypes;
    startupNotify = true;
  };

  # `or`: the switch exists only where lib/features.nix declares it (every host).
  searx = config.features.network.searx.enable or false;
  searxPort = config.services.searx.settings.server.port or 4001;

  cfg = config.features.network.vwebbrowser;

  searxTemplate = "http://localhost:${toString searxPort}/search?q={query}";
  ddgTemplate = "https://duckduckgo.com/?q={query}";

  settings = {
    search_template =
      if searx
      then searxTemplate
      else ddgTemplate;
    https_only = cfg.httpsOnly;
    clear_on_exit = cfg.clearOnExit;
    search_engines =
      lib.optional searx {
        name = "SearXNG";
        keyword = "sx";
        template = searxTemplate;
      }
      ++ [
        {
          name = "DuckDuckGo";
          keyword = "ddg";
          template = ddgTemplate;
        }
        {
          name = "Wikipedia";
          keyword = "wp";
          template = "https://en.wikipedia.org/w/index.php?search={query}";
        }
      ];
  };
in {
  options.features.network.vwebbrowser = {
    geolocation = lib.mkEnableOption "GeoClue (services.geoclue2), so pages allowed the location get one";
    httpsOnly =
      lib.mkEnableOption "HTTPS-only: plain http page loads are upgraded to https (localhost and IP literals excepted); a site without https asks before http, for the session"
      // {default = true;};
    clearOnExit =
      lib.mkEnableOption "clearing cookies, storage and caches on exit, except for sites marked keep me logged in (history and bookmarks stay)"
      // {default = true;};
    default = lib.mkEnableOption "vwebbrowser as the default browser: xdg mime defaults for html and http(s), BROWSER, and per user a desktop-specific mimeapps.list that beats the user's own pin; off, the user's own choice is the default again";
  };

  config = {
    environment.systemPackages = [vwebbrowser desktopItem];

    environment.etc."xdg/vwebbrowser/config.toml".source =
      (pkgs.formats.toml {}).generate "vwebbrowser-config.toml" settings;

    services.geoclue2.enable = lib.mkIf cfg.geolocation true;

    xdg.mime.defaultApplications = lib.mkIf cfg.default (lib.genAttrs webTypes (_: desktopFile));
    environment.sessionVariables.BROWSER = lib.mkIf cfg.default "vwebbrowser";
    environment.etc."xdg/vwebbrowser/mimeapps.list" = lib.mkIf cfg.default {
      text = "[Default Applications]\n" + lib.concatMapStrings (t: "${t}=${desktopFile}\n") webTypes;
    };

    # Runs as each user on every switch and login (nixos-activation.service, user manager).
    system.userActivationScripts.vwebbrowserDefault = ''
      for d in ${lib.escapeShellArgs desktops}; do
        link="$HOME/.config/$d-mimeapps.list"
        ${
        if cfg.default
        then ''
          if [ ! -e "$link" ] && [ ! -L "$link" ]; then
            mkdir -p "$HOME/.config"
            ln -s ${userList} "$link"
          elif [ "$(readlink "$link")" != ${userList} ]; then
            echo "vwebbrowser: $link is the user's own, left alone" >&2
          fi
        ''
        else ''
          if [ "$(readlink "$link")" = ${userList} ]; then rm "$link"; fi
        ''
      }
      done
    '';
  };
}
