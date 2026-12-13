# Rendering acceptance test for vwebbrowser: a real X11 session browsing a site
# served over HTTPS, as the 0.1.0 release gate (leaf-vm-render-release).
#
#   nix build .#checks.x86_64-linux.vwebbrowser-vm -L
#
# server: nginx serving tests/fixtures/site/ (plus a web font and two videos
#   generated below) as https://site.test, with a certificate from a test CA
#   made at build time.
# client: X11 + IceWM (nixpkgs' tests/common/x11.nix), auto-login as alice,
#   the CA in security.pki, and the package from ./default.nix. There is no
#   GPU, so hardware acceleration is off (it renders blank pages without GL).
#
# Every fixture sets document.title to a token only once its check passed
# (else FAIL-<reason>), and the window title follows the selected tab, so the
# assertions read the title through xdotool rather than OCR. index.html is one
# viewport-sized target=_blank link: each click opens the next fixture as a
# background child tab, and Ctrl+Tab then walks the tree depth-first.
#
# Blocking (src/blocker.vlt): the browser loads the package's filter lists
# plus a test list that blocks tracker.test. blocking.html asks tracker.test
# for an image (BLOCK-OK when blocked, ALLOW-OK when loaded; nginx counts the
# requests). The shield switches blocking off for site.test, and the switch
# must survive a restart. The browser log shows the lists compiled on the
# first start and reused from the cache on the next. cosmetic.html needs a
# scriptlet (uBlock Origin's set-constant, from the pinned resources) and a
# procedural :has-text filter (src/cosmetic.vlt): COSMETIC-NOAD-HIDDEN on the
# site's first load, COSMETIC-AD-SHOWN once the shield switched it off.
# youtube.html, served offline as www.youtube.com, carries ad placements in
# its inline player response and a /player fetch; the pinned
# uBlock Origin lists (uAssets, #565) clear both: YT-FIXTURE-CLEAN.
#
# Downloads and internal pages (src/downloads.vlt, src/pages.vlt): file.bin,
# served as an attachment, lands in ~/Downloads byte for byte and is stored
# as done; Ctrl+J opens vwb:downloads (title "Downloads (1)"). internal.html
# tries a vwb-action: link, a vwb: navigation, a vwb: frame and a click on a
# vwb: link: none may load (its title must stay INTERNAL-TRIED). In ask mode
# the download opens a save dialog; closing it cancels the download.
#
# Session and history (src/session.vlt, src/history.vlt): tree.html builds a
# three-level tree (r [r1 [r11], r2]); after a close and a relaunch with no
# address it comes back with r1 selected, and only r1 is requested from the
# server until the others are selected. Ctrl+Tab walks it in the old order,
# Ctrl+W then Ctrl+Shift+T puts r11 back under r1, and the stored tree has the
# same shape. Ctrl+9 picks the last tab (r2), Ctrl+1 / Ctrl+2 the first and
# second, Ctrl+PgDn / Ctrl+PgUp step like Ctrl+Tab (src/keymap.vlt). vwb:history (Ctrl+H, then ?q= searches by title and by address)
# lists as many visits as the visits table has for each.
#
# Bookmarks (src/bookmarks.vlt): Ctrl+D on bookmark.html (title BM-1) stores
# it; Ctrl+Shift+O opens vwb:bookmarks ("Bookmarks (1)"), and ?q= filters
# ("Bookmarks: BM-1 (1)", none for a query nothing matches).
#
# Page tools (src/pagetools.vlt): Ctrl+U on bookmark.html opens
# vwb:source?tab=N as a child tab, titled "Source: <its address>". The find
# bar, zoom, printing, fullscreen and the inspector are not visible in the
# title; unit tests cover their pure parts.
#
# Reader view (src/reader.vlt): bookmark.html is no article (the log says "no
# reader view for ..."); article.html is, so its button shows, and
# Ctrl+Alt+R opens vwb:reader?tab=N, titled "Reader: ARTICLE-1".
#
# Shortcut cheat sheet (src/cheatsheet.vlt, #630): Ctrl+? (Ctrl+Shift+/)
# opens vwb:shortcuts, titled "Shortcuts".
#
# Error pages and sign-in (src/errorpages.vlt): flaky.html drops the
# connection until the test creates /var/lib/vwb-up, so its first load shows
# the failure page ("Can't reach site.test") and Retry reloads it. untrusted.test
# has a self-signed certificate: the TLS page ("Certificate problem: ..."),
# Proceed loads it (PROCEED-OK), and after a restart it is refused again.
# internal.html also tries vwb-action:error/proceed. secret.html is behind
# basic auth: a wrong password brings the dialog back ("... again"), the right
# one loads AUTH-OK, and the password is in no file under the home (grep -rls
# names any; no page carries it, #556), also after a sign-in in the Work
# container and in a private window, each its own network session.
#
# Permissions (src/permissions.vlt): a click on perm.html asks for
# notifications. The inline bar waits (the title stays PERM-asking) until
# Alt+R (remember) and Alt+A, sent back to back and each once; the page gets PERM-granted and site_settings
# stores it. After a restart the same request is granted with no bar.
#
# Site panel (src/sitepanel.vlt): Ctrl+I opens it on its JavaScript switch.
# Switched off, nojs.html reloads keeping its static title NOJS (JS-ON when
# its script runs), also after a restart; switched on, it runs again.
# cookie.html?set stores a cookie and a localStorage item (COOKIE-SET);
# "Clear site data" (four Tabs on) empties both, and the reload reads
# COOKIE-NONE.
#
# Containers (src/containers.vlt): the client's /etc/xdg file defines Work.
# The palette's "New tab in Work" opens a tab in Work's own network session;
# cookie.html?set there reads COOKIE-SET, and the same page in the Default
# tab still reads COOKIE-NONE (no cookie, no localStorage). Work's cookie
# jar is its own file (containers/work/cookies.sqlite), and session_tabs
# stores the tab's container.
#
# Dark mode (src/darkmode.vlt): dark.html titles itself SCHEME-<dark|light>-
# <forced|plain>. It is light by default and dark with gtk-interface-color-scheme=dark
# in the GTK settings file (WebKit reads nothing else);
# the panel's "Force dark mode" (three Tabs on) applies the forced style
# sheet, stored, so a light-theme restart still has it, until switched off.
#
# HTTPS-only and clear on exit (src/privacy.vlt): http://site.test/index.html
# lands on https (INDEX-HTTPS-0) with no request on port 80 (whose answer
# would be FAIL-plain-http), and an https redirect to http is upgraded too.
# plain.test (the client's own nginx, http only) shows "HTTPS-ONLY:
# plain.test"; Continue loads PLAIN-OK, and after a restart it asks again.
# After Proceed on untrusted.test the site panel logs "Not secure". A cookie
# set on site.test is gone after a restart (COOKIE-NONE), and kept
# (COOKIE-SET) once the panel's "Keep me logged in" is on; history and
# bookmarks survive. vwb:settings saves a typed homepage (title "Settings:
# saved"); Ctrl+T then opens it (HOME-OK), and so does a restart; the key the
# client's /etc/xdg file sets (developer_extras, locked) is never written.
# Its keymap row for New tab saved as Ctrl+Y opens a tab at once (no
# restart), and the next start applies the [keys] table again.
# With VWEBBROWSER_UNLOAD_AFTER_MINUTES=1 a background tab is unloaded (the
# log says so, and one WebKitWebProcess fewer runs); Ctrl+Tab back loads it
# again (one more request for its page).
# History and scroll (#710): scroll.html scrolled to y = 2000 comes back
# there (SCROLL-AT-2000, within 50 px) when its unloaded tab is selected, and
# Alt+Left goes to the page before it (HOME-OK); the same after a restart.
# A private window's scroll.html?private is never in session_tabs.
#
# Clear browsing data (#636): with a cookie set in Default and in a Work
# tab, Ctrl+Shift+Delete opens vwb:clear, and the last hour with every box
# ticked empties both jars (COOKIE-NONE in each tab after), the history
# search, the downloads list and the remembered permission; a 2020 visit and
# the bookmarks stay.
#
# Single instance (#502): with one running, a second `vwebbrowser URL` exits
# 0 and the URL opens as a selected tab in the running one (its log says
# "remote open"); `--new-window URL` opens it in a new window. Every other
# subtest waits for /tmp/vwb.exit before it launches again, so each launch
# is a fresh first instance.
#
# CI does not build VM tests on pull requests (only the STIG job, on main), so
# this is run by hand, e.g. on drakkar through .tmp/vnla/vmtest.sh.
#
# The fixtures, nodes and helpers are in vm-common.nix (shared with
# egress-vm-test.nix).
{pkgs}: let
  common = import ./vm-common.nix {inherit pkgs;};
  inherit (common) host tracker untrusted plain youtube launch;
  # GTK 4.20+ reads the dark preference from here when no portal gives one.
  darkGtkSettings = pkgs.writeText "gtk-settings.ini" "[Settings]\ngtk-interface-color-scheme=dark\n";
  # The desktop's PDF handler for Open externally (#507): it records the
  # path it was given.
  pdfOpener = pkgs.writeShellScript "vwb-pdf-opener" ''
    printf '%s\n' "$1" > /tmp/opened-pdf
  '';
  pdfDesktop = pkgs.writeText "vwb-pdf-opener.desktop" ''
    [Desktop Entry]
    Type=Application
    Name=PDF opener (test)
    Exec=${pdfOpener} %f
    MimeType=application/pdf;
  '';
  pdfMimeapps = pkgs.writeText "mimeapps.list" ''
    [Default Applications]
    application/pdf=vwb-pdf-opener.desktop
  '';
  # A second invocation (single instance, #502): the same session as
  # `launch`, but it neither waits for nor records the browser's exit.
  remote = pkgs.writeShellScript "vwebbrowser-remote" ''
    export DISPLAY=:0 GDK_BACKEND=x11
    export XDG_RUNTIME_DIR=/run/user/$(id -u)
    export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
    ${pkgs.lib.getExe common.vwebbrowser} "$@"
  '';
in
  pkgs.testers.runNixOSTest {
    name = "vwebbrowser";
    # The PDF subtest reads the rendered page (#507).
    enableOCR = true;

    # The Tunnel container's SOCKS proxy (#508): microsocks logs every
    # connection it makes, and resolves the names it is given itself
    # (site.test is this node, so nginx sees the proxy's own address).
    # The Relay container's HTTP proxy (#707): tinyproxy, the same way,
    # logging each client and CONNECT line to the journal.
    nodes.server = {
      imports = [common.server];
      networking.firewall.allowedTCPPorts = [1080 3128];
      networking.hosts."127.0.0.1" = [host];
      systemd.services.vwb-socks = {
        wantedBy = ["multi-user.target"];
        serviceConfig.ExecStart = "${pkgs.microsocks}/bin/microsocks -i 0.0.0.0 -p 1080";
      };
      systemd.services.vwb-httpproxy = {
        wantedBy = ["multi-user.target"];
        serviceConfig = {
          DynamicUser = true;
          ExecStart = "${pkgs.tinyproxy}/bin/tinyproxy -d -c ${pkgs.writeText "tinyproxy.conf" ''
            Port 3128
            Listen 0.0.0.0
            ConnectPort 443
            Syslog On
            LogLevel Connect
          ''}";
        };
      };
    };

    # System settings (as the NixOS feature writes them) for vwb:settings to
    # lock, and the Work container (locked too, so the page's Tab order to
    # the keymap rows is unchanged).
    nodes.client = {
      imports = [common.client];
      environment.etc."xdg/vwebbrowser/config.toml".text = ''
        developer_extras = false

        [[containers]]
        name = "Work"
        colour = "#e5484d"

        [[containers]]
        name = "Tunnel"
        colour = "#30a46c"
        proxy = "socks5://server:1080"

        [[containers]]
        name = "Relay"
        colour = "#0090ff"
        proxy = "http://server:3128"

        [[search_engines]]
        name = "Test"
        keyword = "wp"
        template = "https://site.test/search.html?q={query}"
      '';
    };

    testScript = ''
      ${common.prelude}
      start_all()
      server.wait_for_unit("nginx.service")
      server.wait_for_unit("vwb-socks.service")
      server.wait_for_open_port(1080)
      server.wait_for_unit("vwb-httpproxy.service")
      server.wait_for_open_port(3128)
      server.wait_for_open_port(443)

      client.wait_for_x()
      client.wait_for_file("/home/alice/.Xauthority")
      client.succeed("xauth merge ~alice/.Xauthority")
      client.wait_until_succeeds(as_alice("wmctrl -m"), timeout=120)

      with subtest("the CA is trusted and site.test is reachable"):
          client.succeed("curl --fail -sS https://${host}/index.html >/dev/null")

      with subtest("an HTTPS page loads without a TLS error"):
          client.succeed(as_alice("${launch} https://${host}/index.html >/dev/null 2>&1 &"))
          wait_title("INDEX-HTTPS-0")

      with subtest("each target=_blank click opens a background child tab"):
          for n in range(1, 5):
              # Well right of the sidebar, below the address bar: always the page.
              client.succeed(as_alice(
                  "sh -c 'eval $(xdotool getactivewindow getwindowgeometry --shell);"
                  " xdotool mousemove --window $WINDOW $((WIDTH * 3 / 4)) $((HEIGHT * 2 / 3)) click 1'"
              ))
              # The opener stays selected; its title counts the click.
              wait_title(f"INDEX-HTTPS-{n}")
          client.screenshot("tree")

      with subtest("Ctrl+Tab walks the children depth-first; each fixture passed"):
          for token in ["JS-OK-5736396", "CSS-OK", "FONT-OK", "VIDEO-OK"]:
              key("ctrl+Tab")
              wait_title(token)
          key("ctrl+Tab")
          wait_title("INDEX-HTTPS-4")

      with subtest("closing the window exits 0"):
          client.succeed(as_alice("wmctrl -c INDEX-HTTPS-4"))
          client.wait_for_file("/tmp/vwb.exit", timeout=60)
          status = client.succeed("cat /tmp/vwb.exit").strip()
          client.execute("cat /tmp/vwb.log >&2")
          assert status == "0", f"vwebbrowser exited {status}"

      vwb_log = "/home/alice/.local/state/vwebbrowser/log"

      def tracker_hits() -> int:
          return int(server.succeed("grep -c 'GET /pixel.gif' /var/log/nginx/tracker.log || true").strip() or "0")

      def close_and_wait(title: str) -> None:
          client.succeed(as_alice(f"wmctrl -c {title}"))
          client.wait_for_file("/tmp/vwb.exit", timeout=60)
          assert client.succeed("cat /tmp/vwb.exit").strip() == "0"

      with subtest("the lists were compiled on the first start, and WebKit took all of them"):
          client.succeed(f"grep -q 'filter list easylist-.*compiled in' {vwb_log}")
          client.succeed(f"grep -q 'filter list easyprivacy-.*compiled in' {vwb_log}")
          client.succeed(f"grep -q 'filter list test-.*compiled in' {vwb_log}")
          client.fail(f"grep -q 'is not applied' {vwb_log}")
          client.succeed(f"grep -h 'compiled in' {vwb_log} >&2")

      with subtest("the tracker request is blocked by default; the cache is reused on the second start"):
          client.succeed(as_alice("${launch} https://${host}/blocking.html >/dev/null 2>&1 &"))
          wait_title("BLOCK-OK")
          assert tracker_hits() == 0, "the blocked request reached the tracker"
          client.succeed(f"grep -q 'filter list easylist-.*reused the compiled cache' {vwb_log}")
          close_and_wait("BLOCK-OK")

      def vwb_rss_kb() -> str:
          return client.succeed("ps -o rss= -C .vwebbrowser-wrapped | head -n 1").strip()

      with subtest("scriptlets and procedural filters apply on the site's first load"):
          client.succeed(as_alice("${launch} https://${host}/cosmetic.html >/dev/null 2>&1 &"))
          try:
              wait_title("COSMETIC-NOAD-HIDDEN", timeout=120)
          finally:
              client.screenshot("cosmetic")
          client.succeed(f"grep -q 'cosmetic filters: 7 lists (4 trusted) and [0-9]* scriptlets, engine built in' {vwb_log}")
          client.succeed(f"grep -h 'cosmetic filters:' {vwb_log} >&2")
          print(f"vwebbrowser RSS with the cosmetic engine: {vwb_rss_kb()} KB")
          close_and_wait("COSMETIC-NOAD-HIDDEN")

      with subtest("uBlock Origin's own lists clear YouTube's ad placements (#565)"):
          # youtube.html, served offline as www.youtube.com: the pinned uAssets
          # rules prune the inline player response and a /player
          # fetch. YT-FIXTURE-ADS-<inline>-<fetch> names what was left.
          client.succeed(as_alice("${launch} https://${youtube}/youtube.html >/dev/null 2>&1 &"))
          try:
              wait_title("YT-FIXTURE-CLEAN", timeout=120)
          finally:
              client.screenshot("youtube")
          close_and_wait("YT-FIXTURE-CLEAN")
          client.succeed(as_alice("${launch} https://${host}/blocking.html >/dev/null 2>&1 &"))
          wait_title("BLOCK-OK")

      with subtest("the shield switches blocking off for the site: the page reloads and the tracker loads"):
          # The shield is the toolbar's last button, at the window's top right.
          client.succeed(as_alice(
              "sh -c 'eval $(xdotool getactivewindow getwindowgeometry --shell);"
              " xdotool mousemove --window $WINDOW $((WIDTH - 22)) 22 click 1'"
          ))
          try:
              wait_title("ALLOW-OK", timeout=120)
          finally:
              client.screenshot("shield")
          assert tracker_hits() >= 1
          client.succeed(f"grep -q 'blocking switched off for ${host}' {vwb_log}")

      with subtest("the switch survives a restart"):
          close_and_wait("ALLOW-OK")
          client.succeed(as_alice("${launch} https://${host}/blocking.html >/dev/null 2>&1 &"))
          wait_title("ALLOW-OK")
          close_and_wait("ALLOW-OK")

      with subtest("switched off for the site, its scriptlets and procedural filters stay off"):
          client.succeed(as_alice("${launch} https://${host}/cosmetic.html >/dev/null 2>&1 &"))
          wait_title("COSMETIC-AD-SHOWN")
          close_and_wait("COSMETIC-AD-SHOWN")

      downloads_dir = "/home/alice/Downloads"
      state_db = "/home/alice/.local/share/vwebbrowser/state.db"

      def stored(query: str) -> str:
          return f"sqlite3 {state_db} \"{query}\""

      with subtest("an attachment downloads to ~/Downloads with the right bytes; Ctrl+J lists it"):
          client.succeed("curl --fail -sS -o /tmp/expected.bin https://${host}/file.bin")
          client.succeed(as_alice("${launch} https://${host}/file.bin >/dev/null 2>&1 &"))
          client.wait_until_succeeds(f"cmp /tmp/expected.bin {downloads_dir}/file.bin", timeout=120)
          client.wait_until_succeeds(stored("select status from downloads where name = 'file.bin'") + " | grep -qx done", timeout=60)
          key("ctrl+j")
          try:
              wait_title("Downloads (1)", timeout=120)
          finally:
              client.screenshot("downloads")

      with subtest("a web page can neither open vwb: pages nor run vwb-action: links"):
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 https://${host}/internal.html"))
          key("Return")
          wait_title("INTERNAL-TRIED")
          # A click on its viewport-sized link to vwb:downloads does not open it either.
          client.succeed(as_alice(
              "sh -c 'eval $(xdotool getactivewindow getwindowgeometry --shell);"
              " xdotool mousemove --window $WINDOW $((WIDTH * 3 / 4)) $((HEIGHT * 2 / 3)) click 1'"
          ))
          assert title() == "INTERNAL-TRIED", f"a web page opened an internal page: {title()}"
          client.execute(f"grep -h refused {vwb_log} >&2")
          client.succeed(f"grep -q 'refused a vwb-action: address from a web page' {vwb_log}")
          close_and_wait("INTERNAL-TRIED")

      with subtest("in ask mode a download opens a save dialog; closing it cancels the download"):
          client.succeed(as_alice("VWEBBROWSER_DOWNLOAD_ASK=true ${launch} https://${host}/file.bin >/dev/null 2>&1 &"))
          client.wait_until_succeeds(as_alice("xdotool search --name 'Save download'"), timeout=120)
          client.screenshot("ask")
          # Closed like a window (the test closes the browser the same way).
          client.succeed(as_alice("wmctrl -c 'Save download'"))
          client.wait_until_fails(as_alice("xdotool search --name 'Save download'"), timeout=30)
          try:
              client.wait_until_succeeds(stored("select count(*) from downloads where status = 'cancelled'") + " | grep -qx 1", timeout=60)
          finally:
              client.execute(stored("select id, name, status, error from downloads") + " >&2")
              client.execute(f"tail -n 20 {vwb_log} >&2")
          client.fail(f"test -e '{downloads_dir}/file (1).bin'")
          close_and_wait("vwebbrowser")

      tree = "https://${host}/tree.html"
      tree_pages = ["/tree.html", "/tree.html?r1", "/tree.html?r11", "/tree.html?r2"]

      def click_page() -> None:
          client.succeed(as_alice(
              "sh -c 'eval $(xdotool getactivewindow getwindowgeometry --shell);"
              " xdotool mousemove --window $WINDOW $((WIDTH * 3 / 4)) $((HEIGHT * 2 / 3)) click 1'"
          ))

      def requests_for(path: str) -> int:
          out = server.succeed(f"grep -c 'GET {path} ' /var/log/nginx/access.log || true").strip()
          return int(out or "0")

      def as_alice_sql(query: str) -> str:
          # As alice: the browser must still be able to write the database after.
          return client.succeed(as_alice(stored(query))).strip()

      # (pos, parent pos, address) of the first four stored tabs.
      tree_shape = "\n".join([
          f"0|-|{tree}",
          f"1|0|{tree}?r1",
          f"2|1|{tree}?r11",
          f"3|0|{tree}?r2",
      ])
      shape_query = "select pos, ifnull(parent_pos, '-'), url from session_tabs where pos < 4 order by pos"

      with subtest("a three-level tab tree is saved as the window closes"):
          as_alice_sql("delete from session_tabs")
          client.succeed(as_alice(f"${launch} {tree} >/dev/null 2>&1 &"))
          wait_title("T-r")
          click_page()
          wait_title("T-r/1")
          click_page()
          wait_title("T-r/2")
          key("ctrl+Tab")
          wait_title("T-r1")
          click_page()
          wait_title("T-r1/1")
          client.screenshot("session-tree")
          close_and_wait("T-r1/1")
          saved = as_alice_sql(shape_query)
          assert saved == tree_shape, f"saved tree:\n{saved}"
          assert as_alice_sql("select pos from session_tabs where selected = 1") == "1"

      with subtest("a relaunch restores the tree and its selection; only the selected tab loads"):
          before = {p: requests_for(p) for p in tree_pages}
          client.succeed(as_alice("${launch} >/dev/null 2>&1 &"))
          wait_title("T-r1")
          after = {p: requests_for(p) for p in tree_pages}
          assert after["/tree.html?r1"] == before["/tree.html?r1"] + 1, f"r1: {before} -> {after}"
          for p in ["/tree.html", "/tree.html?r11", "/tree.html?r2"]:
              assert after[p] == before[p], f"{p} loaded before it was selected: {before} -> {after}"
          # Depth-first from r1: r11, r2, r (wrapping), r1; each loads as it is selected.
          for t in ["T-r11", "T-r2", "T-r", "T-r1"]:
              key("ctrl+Tab")
              wait_title(t)

      with subtest("Ctrl+W then Ctrl+Shift+T puts the closed tab back in its place"):
          key("ctrl+Tab")
          wait_title("T-r11")
          key("ctrl+w")
          # r11 had no siblings: its parent takes the selection.
          wait_title("T-r1")
          key("ctrl+shift+t")
          wait_title("T-r11")
          # Back between r1 and r2.
          key("ctrl+Tab")
          wait_title("T-r2")
          key("ctrl+shift+Tab")
          wait_title("T-r11")
          key("ctrl+shift+Tab")
          wait_title("T-r1")

      with subtest("Ctrl+1..8 pick the nth tab in tree order, Ctrl+9 the last; Ctrl+PgDn / PgUp step"):
          # Tree order: r, r1, r11, r2.
          for combo, t in [
              ("ctrl+9", "T-r2"),
              ("ctrl+2", "T-r1"),
              ("ctrl+Page_Down", "T-r11"),
              ("ctrl+Page_Up", "T-r1"),
              ("ctrl+1", "T-r"),
              ("ctrl+2", "T-r1"),
          ]:
              key(combo)
              wait_title(t)

      def wait_history(prefix: str) -> str:
          with client.nested(f"waiting for a window title starting {prefix!r}"):
              retry(lambda _last: title().startswith(prefix), 120)
          return title()

      def visits_matching(text: str) -> str:
          return as_alice_sql(f"select count(*) from visits where title like '%{text}%' or url like '%{text}%'")

      with subtest("Ctrl+H lists the visits; the search matches titles and addresses"):
          key("ctrl+h")
          listed = wait_history("History (")
          total = as_alice_sql("select min(count(*), 500) from visits")
          assert listed == f"History ({total})", f"{listed} for {total} visits"
          client.screenshot("history")
          for q in ["T-r2", "?r11"]:
              key("ctrl+l")
              client.succeed(as_alice(f"xdotool type --delay 20 'vwb:history?q={q}'"))
              key("Return")
              found = wait_history(f"History: {q} (")
              n = visits_matching(q)
              assert int(n) >= 1, f"no visit matches {q}"
              assert found == f"History: {q} ({n})", f"{found} for {n} visits matching {q}"
          close_and_wait("History:")

      with subtest("the reopened tab is stored in its old place"):
          saved = as_alice_sql(shape_query)
          assert saved == tree_shape, f"saved tree:\n{saved}"

      def bookmarked_count() -> str:
          return as_alice_sql("select count(*) from bookmarks where title = 'BM-1' and url like '%/bookmark.html'")

      def click_window(name: str) -> None:
          # The window by its title, not the active one: the star's popover may hold the focus.
          client.succeed(as_alice(
              f"sh -c 'w=$(xdotool search --name \"^{name}$\" | head -1);"
              " eval $(xdotool getwindowgeometry --shell $w);"
              " xdotool mousemove --window $w $((WIDTH * 3 / 4)) $((HEIGHT * 2 / 3)) click 1'"
          ))

      def bookmarks_shown(_last: bool) -> bool:
          # Ctrl+Shift+O again until it lands: a popover can swallow a key.
          if title().startswith("Bookmarks ("):
              return True
          key("ctrl+shift+o")
          client.sleep(2)
          return title().startswith("Bookmarks (")

      with subtest("Ctrl+D bookmarks the page; vwb:bookmarks (Ctrl+Shift+O) lists it, and its search filters"):
          as_alice_sql("delete from session_tabs")
          client.succeed(as_alice("${launch} https://${host}/bookmark.html >/dev/null 2>&1 &"))
          wait_title("BM-1")
          assert bookmarked_count() == "0"
          key("ctrl+d")
          retry(lambda _last: bookmarked_count() == "1", 60)
          client.screenshot("bookmark-popover")
          click_window("BM-1")
          with client.nested("waiting for vwb:bookmarks"):
              retry(bookmarks_shown, 60)
          assert title() == "Bookmarks (1)", title()
          client.screenshot("bookmarks")
          for q, n in [("BM-1", 1), ("nothing-like-it", 0)]:
              key("ctrl+l")
              client.succeed(as_alice(f"xdotool type --delay 20 'vwb:bookmarks?q={q}'"))
              key("Return")
              wait_title(f"Bookmarks: {q} ({n})")
          close_and_wait("Bookmarks:")

      with subtest("Ctrl+U opens the page's source in a child tab, titled after the page"):
          as_alice_sql("delete from session_tabs")
          client.succeed(as_alice("${launch} https://${host}/bookmark.html >/dev/null 2>&1 &"))
          wait_title("BM-1")
          key("ctrl+u")
          wait_title("Source: https://${host}/bookmark.html")
          client.screenshot("source")
          close_and_wait("Source:")

      def error_action(tabs: int) -> None:
          # A click on the page's empty right side gives it the focus; Tab
          # walks its links (Retry first, then Proceed) and Return follows one.
          click_page()
          for _ in range(tabs):
              key("Tab")
          key("Return")

      with subtest("a load that fails shows the failure page under its address; Retry loads it"):
          as_alice_sql("delete from session_tabs")
          client.succeed(as_alice("${launch} https://${host}/flaky.html >/dev/null 2>&1 &"))
          wait_title("Can't reach ${host}")
          client.screenshot("load-failed")
          server.succeed("touch /var/lib/vwb-up")
          error_action(1)
          wait_title("RETRY-OK")
          close_and_wait("RETRY-OK")

      def sign_in(name: str, user: str, password: str) -> None:
          # The dialog by its title, activated, then typed into: keys sent
          # to another window do not reach it.
          client.wait_until_succeeds(as_alice(f"xdotool search --name '^{name}$'"), timeout=120)
          client.screenshot("sign-in")
          client.succeed(as_alice(
              f"sh -c 'w=$(xdotool search --name \"^{name}$\" | head -1);"
              " xdotool windowactivate --sync $w || xdotool windowfocus --sync $w;"
              f" xdotool type --delay 40 {user}; xdotool key Return;"
              f" xdotool type --delay 40 {password}; xdotool key Return'"
          ))

      def assert_no_password() -> None:
          # Anywhere under the home, by name (#556): no page carries the
          # password (vm-common.nix checks), so a match is the browser's.
          _, out = client.execute("grep -rls opensesame /home/alice")
          files = out.split()
          assert not files, f"the sign-in password is on disk: {files}"

      with subtest("sign-in: a wrong password asks again, the right one loads the page, and nothing keeps it"):
          as_alice_sql("delete from session_tabs")
          client.succeed(as_alice("${launch} https://${host}/secret.html >/dev/null 2>&1 &"))
          sign_in("Sign in to ${host}", "alice", "wrong")
          sign_in("Sign in to ${host} again", "alice", "opensesame")
          wait_title("AUTH-OK")
          close_and_wait("AUTH-OK")
          assert_no_password()

      untrusted_url = "https://${untrusted}/proceed.html"
      tls_title = "Certificate problem: ${untrusted}"

      def wait_tls_page() -> None:
          # On the first load, with no reload (#532). A load WebKit reports
          # as cancelled by no one is tried once more by the browser; the
          # log says so, and the test prints it.
          wait_title(tls_title, timeout=60)
          client.execute(f"grep 'was interrupted' {vwb_log} >&2")

      with subtest("an untrusted certificate shows the TLS page; Proceed loads the site, for this session only"):
          as_alice_sql("delete from session_tabs")
          client.succeed(as_alice(f"${launch} {untrusted_url} >/dev/null 2>&1 &"))
          wait_tls_page()
          client.screenshot("tls-error")
          client.succeed(f"grep -q 'the certificate of ${untrusted} is not accepted (unknown issuer' {vwb_log}")
          error_action(2)
          wait_title("PROCEED-OK")
          client.succeed(f"grep -q 'proceeding to ${untrusted} despite its certificate' {vwb_log}")
          close_and_wait("PROCEED-OK")
          # Never stored: after a restart the certificate is refused again.
          as_alice_sql("delete from session_tabs")
          client.succeed(as_alice(f"${launch} {untrusted_url} >/dev/null 2>&1 &"))
          wait_tls_page()
          close_and_wait("Certificate")

      def wait_logged(text: str) -> None:
          try:
              client.wait_until_succeeds(f"grep -qF '{text}' {vwb_log}", timeout=60)
          except Exception:
              client.execute(f"tail -n 20 {vwb_log} >&2; cat /tmp/vwb.log >&2")
              raise

      with subtest("reader view: an article gets the button and opens at vwb:reader; a non-article does not"):
          # The log keeps only a page's origin, so each launch starts it empty:
          # the line is then this page's.
          as_alice_sql("delete from session_tabs")
          client.succeed(f"truncate -s 0 {vwb_log}")
          client.succeed(as_alice("${launch} https://${host}/bookmark.html >/dev/null 2>&1 &"))
          wait_title("BM-1")
          wait_logged("no reader view for https://${host}")
          assert "reader view offered" not in client.succeed(f"cat {vwb_log}")
          close_and_wait("BM-1")
          as_alice_sql("delete from session_tabs")
          client.succeed(f"truncate -s 0 {vwb_log}")
          client.succeed(as_alice("${launch} https://${host}/article.html >/dev/null 2>&1 &"))
          wait_title("ARTICLE-1")
          wait_logged("reader view offered for https://${host}")
          key("ctrl+alt+r")
          wait_title("Reader: ARTICLE-1")
          client.screenshot("reader")
          close_and_wait("Reader:")

      with subtest("Ctrl+? opens the shortcut cheat sheet, vwb:shortcuts (#630)"):
          as_alice_sql("delete from session_tabs")
          client.succeed(as_alice("${launch} https://${host}/bookmark.html >/dev/null 2>&1 &"))
          wait_title("BM-1")
          # Ctrl+? is Ctrl+Shift+/ on the VM's US keyboard.
          key("ctrl+shift+slash")
          wait_title("Shortcuts")
          client.screenshot("shortcuts")
          close_and_wait("Shortcuts")

      # RESEARCH 1 of #507: WebKitGTK 2.54 shows a PDF itself (its built-in
      # PDF.js); were it a download instead, doc.pdf would land in Downloads.
      # The viewer runs in a document of its own, so the page's title stays
      # empty (the window shows "vwebbrowser"): OCR reads the rendered text.
      with subtest("PDF: doc.pdf renders in its tab (WebKit's PDF.js); Ctrl+S downloads it; Ctrl+Shift+E opens it with the desktop's handler; pdf_inline = false downloads it (#507)"):
          client.succeed(as_alice("install -D -m 0644 ${pdfDesktop} ~/.local/share/applications/vwb-pdf-opener.desktop"))
          client.succeed(as_alice("install -D -m 0644 ${pdfMimeapps} ~/.config/mimeapps.list"))
          client.succeed("curl --fail -sS -o /tmp/expected.pdf https://${host}/doc.pdf")
          as_alice_sql("delete from session_tabs")
          client.succeed(as_alice("${launch} https://${host}/doc.pdf >/dev/null 2>&1 &"))
          try:
              client.wait_for_text("PDF fixture", timeout=120)
          finally:
              print(f"PDF tab title: {title()!r}")
              client.screenshot("pdf")
          client.fail(f"test -e {downloads_dir}/doc.pdf")
          key("ctrl+s")
          client.wait_until_succeeds(f"cmp /tmp/expected.pdf {downloads_dir}/doc.pdf", timeout=60)
          key("ctrl+shift+e")
          client.wait_until_succeeds("test -s /tmp/opened-pdf", timeout=60)
          opened = client.succeed("cat /tmp/opened-pdf").strip()
          assert opened == f"{downloads_dir}/doc (1).pdf", opened
          client.succeed(f"cmp /tmp/expected.pdf {shlex.quote(opened)}")
          wait_logged("opening externally: https://${host}")
          close_and_wait("vwebbrowser")
          as_alice_sql("delete from session_tabs")
          client.succeed(as_alice("VWEBBROWSER_PDF_INLINE=false ${launch} https://${host}/doc.pdf >/dev/null 2>&1 &"))
          client.wait_until_succeeds(f"cmp /tmp/expected.pdf '{downloads_dir}/doc (2).pdf'", timeout=120)
          key("ctrl+j")
          retry(lambda _last: title().startswith("Downloads ("), 60)
          close_and_wait("Downloads")

      def perm_page() -> None:
          as_alice_sql("delete from session_tabs")
          client.succeed(as_alice("${launch} https://${host}/perm.html >/dev/null 2>&1 &"))
          wait_title("PERM-ready")
          click_page()

      with subtest("a notification request shows the bar; Alt+R, Alt+A allow and remember it; after a restart no bar asks"):
          perm_page()
          wait_title("PERM-asking")
          wait_logged("site.test asks for notifications")
          client.sleep(2)
          client.screenshot("permission-bar")
          assert title() == "PERM-asking", title()
          # The bar is part of the window: activate it, then its keys.
          client.succeed(as_alice("sh -c 'xdotool windowactivate --sync $(xdotool search --name \"^PERM-asking$\" | head -1)'"))
          # Alt+R then Alt+A at once (xdotool's 12 ms apart), each pressed
          # once: the bar's keys are the keymap's alone (no mnemonics, #490),
          # so the first Alt+A answers.
          key("alt+r alt+a")
          wait_logged("notifications for site.test: allowed (remembered)")
          wait_title("PERM-granted", timeout=60)
          stored_json = as_alice_sql("select json from site_settings where host = '${host}'")
          assert '"notifications":true' in stored_json, stored_json
          close_and_wait("PERM-granted")
          perm_page()
          wait_title("PERM-granted", timeout=60)
          close_and_wait("PERM-granted")

      def site_panel(keys: str, logged: str) -> None:
          # Ctrl+I opens the panel with the keyboard on its JavaScript switch
          # (Return flips a GtkSwitch; space does not);
          # `keys` then reach a control. A missed key is tried again (Escape
          # closes a panel that did not get it).
          def pressed(_last: bool) -> bool:
              key("ctrl+i")
              client.sleep(2)
              key(keys)
              try:
                  client.wait_until_succeeds(f"grep -qF '{logged}' {vwb_log}", timeout=10)
                  return True
              except Exception:
                  key("Escape")
                  return False
          with client.nested(f"site panel: {keys} until the log says {logged!r}"):
              retry(pressed, 60)

      def launch_at(url: str, token: str, env: str = "") -> None:
          as_alice_sql("delete from session_tabs")
          client.succeed(as_alice(f"{env}${launch} '{url}' >/dev/null 2>&1 &"))
          wait_title(token)
          client.succeed(as_alice(f"sh -c 'xdotool windowactivate --sync $(xdotool search --name \"^{token}$\" | head -1)'"))

      def page(path: str, token: str) -> None:
          launch_at(f"https://${host}/{path}", token)

      with subtest("search keywords: `wp foo bar` in the address bar loads the /etc/xdg test engine's search (#635)"):
          page("home.html", "HOME-OK")
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 'wp foo bar'"))
          key("Return")
          wait_title("SEARCH-OK", timeout=60)
          client.screenshot("search-keyword")
          server.succeed("grep -q 'GET /search.html?q=foo%20bar ' /var/log/nginx/access.log")
          close_and_wait("SEARCH-OK")

      with subtest("site panel: JavaScript off for the site keeps nojs.html's static title, also after a restart; on again runs it"):
          page("nojs.html", "JS-ON")
          site_panel("Return", "JavaScript off for site.test")
          client.screenshot("site-panel")
          wait_title("NOJS", timeout=60)
          stored_json = as_alice_sql("select json from site_settings where host = '${host}'")
          assert '"javascript":false' in stored_json, stored_json
          close_and_wait("NOJS")
          page("nojs.html", "NOJS")
          client.sleep(3)
          assert title() == "NOJS", title()
          site_panel("Return", "JavaScript on for site.test")
          wait_title("JS-ON", timeout=60)
          close_and_wait("JS-ON")

      with subtest("site panel: clear site data removes the site's cookie and storage; the page reloads without them"):
          page("cookie.html?set", "COOKIE-SET")
          # From the JavaScript switch: blocking, keep me logged in, force dark, Clear.
          site_panel("Tab Tab Tab Tab Return", "site data for site.test cleared")
          wait_title("COOKIE-NONE", timeout=60)
          close_and_wait("COOKIE-NONE")

      with subtest("containers: a cookie and storage set in Work are not seen in Default; Work has its own jar; the session keeps the container"):
          page("hints.html", "HINTS-READY")
          # The palette's "New tab in Work" (the container from /etc/xdg).
          key("ctrl+shift+p")
          client.sleep(1)
          client.succeed(as_alice("xdotool type --delay 40 'new tab in work'"))
          client.sleep(1)
          key("Return")
          wait_logged("opened in container work")
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 'https://${host}/cookie.html?set'"))
          key("Return")
          wait_title("COOKIE-SET", timeout=60)
          client.screenshot("containers")
          # A sign-in in Work's own session keeps nothing either (#556).
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 'https://${host}/secret.html'"))
          key("Return")
          sign_in("Sign in to ${host}", "alice", "opensesame")
          wait_title("AUTH-OK", timeout=60)
          # Back to the Default tab: the same page there finds neither.
          key("ctrl+Tab")
          wait_title("HINTS-READY", timeout=60)
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 'https://${host}/cookie.html'"))
          key("Return")
          wait_title("COOKIE-NONE", timeout=60)
          client.wait_until_succeeds("test -s /home/alice/.local/share/vwebbrowser/containers/work/cookies.sqlite", timeout=30)
          client.succeed("test -s /home/alice/.local/share/vwebbrowser/cookies.sqlite")
          retry(lambda _last: as_alice_sql("select container from session_tabs order by pos").split() == ["work"], 30)
          close_and_wait("COOKIE-NONE")
          assert_no_password()

      def jar_cookies() -> str:
          return client.succeed(as_alice("sqlite3 /home/alice/.local/share/vwebbrowser/cookies.sqlite \"select count(*) from moz_cookies where name = 'vwb'\"")).strip()

      def cookie_visits() -> str:
          return as_alice_sql("select count(*) from visits where url like '%cookie.html%'")

      def window_named(name: str) -> bool:
          return client.execute(as_alice(f"xdotool search --name '^{name}$'"))[0] == 0

      with subtest("windows: Ctrl+N opens a window with its own tree; a private window (Ctrl+Shift+N) leaves no history, cookies or saved session; the palette moves a tab to another window (#501)"):
          page("hints.html", "HINTS-READY")
          key("ctrl+n")
          wait_logged("window 2 opened")
          client.sleep(2)
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 'https://${host}/nojs.html'"))
          key("Return")
          wait_title("JS-ON", timeout=60)
          assert window_named("HINTS-READY"), "window 1 is gone"
          # One saved tree per window.
          retry(lambda _last: as_alice_sql("select win from session_tabs order by pos").split() == ["0", "1"], 30)
          client.screenshot("windows")

          jar_before, visits_before = jar_cookies(), cookie_visits()
          key("ctrl+shift+n")
          wait_logged("window 3 opened (private)")
          client.sleep(2)
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 'https://${host}/cookie.html?set'"))
          key("Return")
          wait_title("COOKIE-SET (private)", timeout=60)
          client.screenshot("private-window")
          # A sign-in in the private session keeps nothing either (#556).
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 'https://${host}/secret.html'"))
          key("Return")
          sign_in("Sign in to ${host}", "alice", "opensesame")
          wait_title("AUTH-OK (private)", timeout=60)
          # Saved sessions stay the two normal windows; no visit is recorded.
          client.sleep(3)
          assert as_alice_sql("select count(*) from session_tabs where url like '%cookie%'") == "0"
          assert cookie_visits() == visits_before, (cookie_visits(), visits_before)
          # Its last tab closes the private window (and its session) only.
          key("ctrl+w")
          wait_logged("window 3 closed")
          assert cookie_visits() == visits_before, (cookie_visits(), visits_before)
          assert jar_cookies() == jar_before, (jar_cookies(), jar_before)
          client.succeed("test ! -e '/home/alice/.local/share/vwebbrowser/containers/:private'")
          assert_no_password()

          # Window 2's tab moves into window 1, which window 2 goes with.
          client.succeed(as_alice("sh -c 'xdotool windowactivate --sync $(xdotool search --name \"^JS-ON$\" | head -1)'"))
          client.sleep(1)
          key("ctrl+shift+p")
          client.sleep(1)
          client.succeed(as_alice("xdotool type --delay 40 'move tab to window 1'"))
          client.sleep(1)
          key("Return")
          wait_logged("moved to window 1 with 0 more")
          wait_logged("window 2 closed")
          wait_title("JS-ON", timeout=60)
          assert not window_named("HINTS-READY"), "window 1 shows the moved tab"
          retry(lambda _last: as_alice_sql("select win from session_tabs order by pos").split() == ["0", "0"], 30)
          # The private cookie never reached the Default jar.
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 'https://${host}/cookie.html'"))
          key("Return")
          wait_title("COOKIE-NONE", timeout=60)
          close_and_wait("COOKIE-NONE")

      with subtest("dark mode: prefers-color-scheme follows the GTK theme; forced dark switches per site in the panel, kept after a restart"):
          page("dark.html", "SCHEME-light-plain")
          close_and_wait("SCHEME-light-plain")
          # WebKitGTK 2.54 on GTK 4.20+ reads only gtk-interface-color-scheme:
          # the portal's color-scheme on Wayland; here (X11, no portal) the
          # user's GTK settings file.
          gtk_ini = "/home/alice/.config/gtk-4.0/settings.ini"
          client.succeed(as_alice(f"install -D -m 0644 ${darkGtkSettings} {gtk_ini}"))
          page("dark.html", "SCHEME-dark-plain")
          # From the JavaScript switch: blocking, keep me logged in, force dark.
          site_panel("Tab Tab Tab Return", "forced dark on for ${host}")
          wait_title("SCHEME-dark-forced", timeout=60)
          client.screenshot("forced-dark")
          stored_json = as_alice_sql("select json from site_settings where host = '${host}'")
          assert '"force_dark":true' in stored_json, stored_json
          close_and_wait("SCHEME-dark-forced")
          client.succeed(f"rm {gtk_ini}")
          page("dark.html", "SCHEME-light-forced")
          site_panel("Tab Tab Tab Return", "forced dark off for ${host}")
          wait_title("SCHEME-light-plain", timeout=60)
          close_and_wait("SCHEME-light-plain")

      def http_requests() -> int:
          return int(server.succeed("cat /var/log/nginx/http.log 2>/dev/null | wc -l").strip())

      with subtest("HTTPS-only: http://site.test lands on https with no plain request; a redirect to http is upgraded"):
          launch_at("http://${host}/index.html", "INDEX-HTTPS-0")
          assert http_requests() == 0, "a plain http request reached site.test"
          close_and_wait("INDEX-HTTPS-0")
          launch_at("https://${host}/to-http", "INDEX-HTTPS-0")
          client.execute("echo " + shlex.quote(f"plain http requests after the redirect: {http_requests()}") + " >&2")
          close_and_wait("INDEX-HTTPS-0")

      with subtest("HTTPS-only: plain.test shows HTTPS-ONLY; Continue loads it over http, for this session only"):
          launch_at("http://${plain}/plain.html", "HTTPS-ONLY: ${plain}")
          client.screenshot("https-only")
          # Retry, then Continue.
          error_action(2)
          wait_title("PLAIN-OK")
          client.succeed(f"grep -q 'plain http allowed for ${plain}, for this session' {vwb_log}")
          close_and_wait("PLAIN-OK")
          launch_at("http://${plain}/plain.html", "HTTPS-ONLY: ${plain}")
          close_and_wait("HTTPS-ONLY")

      with subtest("after Proceed on untrusted.test the site panel says Not secure"):
          as_alice_sql("delete from session_tabs")
          client.succeed(as_alice(f"${launch} {untrusted_url} >/dev/null 2>&1 &"))
          wait_tls_page()
          error_action(2)
          wait_title("PROCEED-OK")
          client.succeed(as_alice("sh -c 'xdotool windowactivate --sync $(xdotool search --name \"^PROCEED-OK$\" | head -1)'"))
          site_panel("Escape", "site panel for ${untrusted}: Not secure: certificate accepted manually")
          client.screenshot("not-secure")
          close_and_wait("PROCEED-OK")

      with subtest("clear on exit: a cookie is gone after a restart, kept for a keep-logged-in site; history and bookmarks stay"):
          visits_before = int(as_alice_sql("select count(*) from visits"))
          bookmarks_before = bookmarked_count()
          assert visits_before > 0 and bookmarks_before != "0", (visits_before, bookmarks_before)
          page("cookie.html?set", "COOKIE-SET")
          close_and_wait("COOKIE-SET")
          client.succeed(f"grep -q 'clear on exit: [0-9]* site records removed' {vwb_log}")
          page("cookie.html", "COOKIE-NONE")
          close_and_wait("COOKIE-NONE")
          page("cookie.html?set", "COOKIE-SET")
          # From the JavaScript switch: blocking, then keep me logged in.
          site_panel("Tab Tab Return", "keep me logged in on for ${host}")
          stored_json = as_alice_sql("select json from site_settings where host = '${host}'")
          assert '"keep_logged_in":true' in stored_json, stored_json
          close_and_wait("COOKIE-SET")
          page("cookie.html", "COOKIE-SET")
          close_and_wait("COOKIE-SET")
          assert int(as_alice_sql("select count(*) from visits")) >= visits_before
          assert bookmarked_count() == bookmarks_before

      with subtest("vwb:settings: a saved homepage opens in the next new tab and after a restart; the /etc/xdg key is locked and never written"):
          user_cfg = "/home/alice/.config/vwebbrowser/config.toml"
          client.succeed(f"rm -f {user_cfg}")
          page("home.html", "HOME-OK")
          # Typed in the address bar, so the page gets the keyboard; its first
          # editable field, the homepage, has the focus (autofocus).
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 vwb:settings"))
          key("Return")
          wait_title("Settings")
          key("ctrl+a")
          client.succeed(as_alice("xdotool type --delay 20 https://${host}/home.html"))
          key("Return")
          wait_title("Settings: saved")
          client.screenshot("settings")
          client.succeed(f"grep -qx 'homepage = \"https://${host}/home.html\"' {user_cfg}")
          # developer_extras is set in /etc/xdg (locked); hardware acceleration by the environment.
          client.fail(f"grep -q developer_extras {user_cfg}")
          client.fail(f"grep -q hardware_acceleration {user_cfg}")
          client.succeed(f"grep -q 'vwb:settings: Saved to {user_cfg}' {vwb_log}")
          # Live: the next new tab opens the new homepage.
          key("ctrl+t")
          wait_title("HOME-OK")
          close_and_wait("HOME-OK")
          # Kept: with no address and no session, a restart opens it too.
          as_alice_sql("delete from session_tabs")
          client.succeed(as_alice("${launch} >/dev/null 2>&1 &"))
          wait_title("HOME-OK")
          close_and_wait("HOME-OK")
          client.succeed(f"rm -f {user_cfg}")

      with subtest("vwb:settings: a remapped New Tab key works at once, without a restart (#498)"):
          page("home.html", "HOME-OK")
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 vwb:settings"))
          key("Return")
          wait_title("Settings")
          key("ctrl+a")
          client.succeed(as_alice("xdotool type --delay 20 https://${host}/home.html"))
          # The thirteen free settings fields (developer_extras is locked by
          # /etc/xdg, hardware acceleration by the environment), then the
          # first keymap row: New tab.
          for _ in range(13):
              key("Tab")
          key("ctrl+a")
          client.succeed(as_alice("xdotool type --delay 20 Ctrl+Y"))
          key("Return")
          wait_title("Settings: saved")
          client.screenshot("settings-keys")
          client.succeed(f"grep -qx 'new_tab = \\[\"Ctrl+Y\"\\]' {user_cfg}")
          # Live: Ctrl+Y opens a new tab (on the saved homepage) in this
          # same browser.
          key("ctrl+y")
          wait_title("HOME-OK")
          client.succeed(f"grep -q 'vwb:settings: Saved to {user_cfg}' {vwb_log}")
          close_and_wait("HOME-OK")
          # At the next start the table is applied from the file.
          as_alice_sql("delete from session_tabs")
          client.succeed(as_alice("${launch} >/dev/null 2>&1 &"))
          wait_title("HOME-OK")
          # Ctrl+Y makes a second tab: it goes to tree.html, and closing it
          # leaves the first (had Ctrl+Y done nothing, Ctrl+W would close the
          # only tab and quit).
          key("ctrl+y")
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 https://${host}/tree.html"))
          key("Return")
          wait_title("T-r")
          key("ctrl+w")
          wait_title("HOME-OK")
          client.succeed(f"grep -q 'keymap: 1 actions remapped' {vwb_log}")
          close_and_wait("HOME-OK")
          client.succeed(f"rm -f {user_cfg}")

      with subtest("spell checking: the wrapper puts the en_US hunspell dictionary on XDG_DATA_DIRS; misspelled words in a textarea (screenshot spell, #503)"):
          page("spell.html", "SPELL")
          # The wrapper execs with argv[0] = bin/vwebbrowser: match the binary.
          pid = client.succeed("ps -o pid= -C .vwebbrowser-wrapped | head -n 1").strip()
          # enchant's hunspell provider reads <dir>/hunspell for every entry.
          client.succeed(f"for d in $(tr '\\0' '\\n' < /proc/{pid}/environ | sed -n 's/^XDG_DATA_DIRS=//p' | tr : ' '); do test -f $d/hunspell/en_US.dic && exit 0; done; exit 1")
          click_page()
          key("Tab")
          client.succeed(as_alice("xdotool type --delay 20 'Thiss sentense has mispeled wordz and a correct one '"))
          client.sleep(3)
          client.screenshot("spell")
          close_and_wait("SPELL")

      def web_processes() -> int:
          return int(client.succeed("pgrep -c -u alice -f WebKitWebProcess || true").strip() or "0")

      with subtest("unloading: an idle background tab loses its web process, dimmed, and loads again when selected"):
          as_alice_sql("delete from session_tabs")
          client.succeed(as_alice("VWEBBROWSER_UNLOAD_AFTER_MINUTES=1 ${launch} https://${host}/home.html >/dev/null 2>&1 &"))
          wait_title("HOME-OK")
          key("ctrl+t")
          client.succeed(as_alice("xdotool type --delay 20 https://${host}/tree.html"))
          key("Return")
          wait_title("T-r")
          loaded = web_processes()
          homes = requests_for("/home.html")
          # Due at the second tick (more than one minute in the background).
          client.wait_until_succeeds(f"grep -q 'tab #1: unloaded while idle' {vwb_log}", timeout=240)
          client.wait_until_succeeds(f"test $(pgrep -c -u alice -f WebKitWebProcess) -lt {loaded}", timeout=60)
          client.screenshot("unloaded")
          assert title() == "T-r", title()
          key("ctrl+Tab")
          wait_title("HOME-OK")
          assert requests_for("/home.html") == homes + 1, "the unloaded tab did not load again"
          close_and_wait("HOME-OK")

      def logged_count(text: str) -> int:
          return int(client.succeed(f"grep -cF '{text}' {vwb_log} || true").strip() or "0")

      def wait_logged_more(text: str, seen: int, timeout: int = 60) -> None:
          client.wait_until_succeeds(f"test $(grep -cF '{text}' {vwb_log}) -gt {seen}", timeout=timeout)

      with subtest("history and scroll: an unloaded tab comes back where it was scrolled, and Back goes to the page before; the same after a restart; a private tab's state is never saved (#710)"):
          as_alice_sql("delete from session_tabs")
          unloads = logged_count("tab #1: unloaded while idle")
          client.succeed(as_alice("VWEBBROWSER_UNLOAD_AFTER_MINUTES=1 ${launch} https://${host}/home.html >/dev/null 2>&1 &"))
          wait_title("HOME-OK")
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 https://${host}/scroll.html"))
          key("Return")
          wait_title("SCROLL-0")
          key("s")
          wait_title("SCROLL-AT-2000")
          key("ctrl+t")
          client.succeed(as_alice("xdotool type --delay 20 https://${host}/tree.html"))
          key("Return")
          wait_title("T-r")
          wait_logged_more("tab #1: unloaded while idle", unloads, timeout=240)
          # Woken: WebKit's saved state, not a fresh load of the address.
          key("ctrl+Tab")
          wait_title("SCROLL-AT-2000", timeout=60)
          client.screenshot("scroll-woken")
          key("alt+Left")
          wait_title("HOME-OK")
          key("alt+Right")
          wait_title("SCROLL-AT-2000", timeout=60)
          close_and_wait("SCROLL-AT-2000")
          assert as_alice_sql("select count(*) from session_tabs where url like '%/scroll.html' and length(state) > 0") == "1", as_alice_sql("select url, length(state) from session_tabs")
          # Restarted: the selected tab restores its history and position.
          client.succeed(as_alice("${launch} >/dev/null 2>&1 &"))
          wait_title("SCROLL-AT-2000", timeout=60)
          client.screenshot("scroll-restarted")
          key("alt+Left")
          wait_title("HOME-OK")
          # A private window's tab: its state stays in memory.
          privates = logged_count("opened (private)")
          key("ctrl+shift+n")
          wait_logged_more("opened (private)", privates)
          client.sleep(2)
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 'https://${host}/scroll.html?private'"))
          key("Return")
          wait_title("SCROLL-0 (private)", timeout=60)
          key("s")
          wait_title("SCROLL-AT-2000 (private)")
          client.sleep(3)
          assert as_alice_sql("select count(*) from session_tabs where url like '%?private%'") == "0"
          private_closed = logged_count("window 2 closed")
          key("ctrl+w")
          wait_logged_more("window 2 closed", private_closed)
          close_and_wait("HOME-OK")
          assert as_alice_sql("select count(*) from session_tabs where url like '%?private%'") == "0"
          assert as_alice_sql("select count(*) from session_tabs where length(state) > 0") != "0"

      # The client has no sound card, and WebKit plays nothing without a sink:
      # audio.html never fires `playing`, so is-playing-audio stays off (the
      # speaker while playing is the app tests'). A muted tab shows the muted
      # speaker whether it plays or not: that state is real here.
      with subtest("muting: Ctrl+M mutes the tab (the muted speaker shows in its row), again unmutes (#631)"):
          page("audio.html", "AUDIO-PAGE")
          key("ctrl+m")
          client.wait_until_succeeds(f"grep -q 'tab #1: muted' {vwb_log}", timeout=30)
          client.sleep(1)
          client.screenshot("audio-muted")
          key("ctrl+m")
          client.wait_until_succeeds(f"grep -q 'tab #1: unmuted' {vwb_log}", timeout=30)
          client.execute(f"grep -h 'tab #1: playing audio' {vwb_log} >&2")
          # AUDIO-PAGE, or AUDIO-PLAYING when the VM plays it: wmctrl matches a substring.
          close_and_wait("AUDIO-")

      def mouse_click(button: int) -> None:
          client.succeed(as_alice(
              "sh -c 'eval $(xdotool getactivewindow getwindowgeometry --shell);"
              f" xdotool mousemove --window $WINDOW $((WIDTH * 3 / 4)) $((HEIGHT * 2 / 3)) click {button}'"
          ))

      with subtest("mouse side buttons: 8 goes back, 9 forward; a left click on the page still follows its link (#633)"):
          # back.html is one page-wide link to home.html (HOME-OK).
          page("back.html", "BACK-READY")
          mouse_click(1)
          wait_title("HOME-OK")
          mouse_click(8)
          wait_title("BACK-READY")
          mouse_click(9)
          wait_title("HOME-OK")
          client.screenshot("mouse-forward")
          close_and_wait("HOME-OK")

      def toolbar_click(x: int, button: int) -> None:
          client.succeed(as_alice(
              "sh -c 'eval $(xdotool getactivewindow getwindowgeometry --shell);"
              f" xdotool mousemove --window $WINDOW {x} 22 click {button}'"
          ))

      with subtest("history menu: a right-click on Back lists B and A, newest first; picking A goes there and Forward is on; Shift+Alt+Left / Right open the menus (#711)"):
          # A = home.html, B = back.html, C = middle.html, in one tab. Back
          # is the toolbar's first button (the sidebar is 260 px), Forward
          # the next one.
          page("home.html", "HOME-OK")
          for hm_path, hm_title in [("back.html", "BACK-READY"), ("middle.html", "MIDDLE-READY")]:
              key("ctrl+l")
              client.succeed(as_alice(f"xdotool type --delay 20 'https://${host}/{hm_path}'"))
              key("Return")
              wait_title(hm_title, timeout=60)
          toolbar_click(282, 3)
          client.sleep(1)
          client.screenshot("history-menu-back")
          # The second entry is A only when the menu lists B, then A.
          key("Down")
          key("Return")
          wait_title("HOME-OK")
          toolbar_click(320, 1)
          wait_title("BACK-READY")
          key("shift+alt+Left")
          client.sleep(1)
          client.screenshot("history-menu-key")
          key("Return")
          wait_title("HOME-OK")
          key("shift+alt+Right")
          client.sleep(1)
          key("Down")
          key("Return")
          wait_title("MIDDLE-READY")
          close_and_wait("MIDDLE-READY")

      with subtest("acceleration never: a page that starts a view transition keeps its web process, and is alive 20 s on (#566)"):
          # The VM runs hardware_acceleration = never. viewtransition.html
          # checks for document.startViewTransition first, as YouTube does,
          # and titles itself VT-ALIVE 20 s on. Without #566 WebKit aborts
          # the web process in that call and the tab comes back as "New tab".
          page("viewtransition.html", "VT-UNSUPPORTED")
          wait_logged("pages get no View Transitions API")
          wait_title("VT-ALIVE", timeout=60)
          client.sleep(20)
          assert title() == "VT-ALIVE", f"20 s after VT-ALIVE the window is {title()!r}"
          close_and_wait("VT-ALIVE")

      with subtest("user scripts and styles: a script and a site style apply; Disable on vwb:scripts stops the script; a style changed on disk applies without a restart"):
          cfg = "/home/alice/.config/vwebbrowser"
          client.succeed(as_alice(f"mkdir -p {cfg}/scripts {cfg}/styles"))
          client.succeed(as_alice(f"install -m 0644 ${./tests/fixtures/userscripts/mark.user.js} {cfg}/scripts/mark.user.js"))
          client.succeed(as_alice(f"install -m 0644 ${./tests/fixtures/userscripts/site.test.css} {cfg}/styles/site.test.css"))
          page("userscript.html", "US-SCRIPT-STYLE")
          client.succeed(f"grep -q 'user scripts and styles: 2 active of 2, 0 with problems' {vwb_log}")
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 vwb:scripts"))
          key("Return")
          wait_title("User scripts and styles")
          client.screenshot("userscripts")
          # The page's first link is the script's Disable (files in name order).
          key("Tab")
          key("Return")
          retry(lambda _last: as_alice_sql("select enabled from user_content where file = 'scripts/mark.user.js'") == "0", 60)
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 https://${host}/userscript.html"))
          key("Return")
          wait_title("US-NOSCRIPT-STYLE")
          # Emptied on disk: the next poll sends the change, a reload applies it.
          client.succeed(as_alice(f"sh -c ': > {cfg}/styles/site.test.css'"))
          client.sleep(5)
          key("F5")
          wait_title("US-NOSCRIPT-NOSTYLE")
          close_and_wait("US-NOSCRIPT-NOSTYLE")
          client.succeed(f"rm -rf {cfg}/scripts {cfg}/styles")
          as_alice_sql("delete from user_content")

      with subtest("vwb:import lists a LibreWolf profile; its Import adds the bookmarks and visits, a second adds nothing (#500)"):
          lw = "/home/alice/.librewolf"
          client.succeed(as_alice(f"mkdir -p {lw}/wxyz.default"))
          client.succeed(as_alice(f"install -m 0644 ${./tests/fixtures/import/home/.librewolf/profiles.ini} {lw}/profiles.ini"))
          client.succeed(as_alice(f"install -m 0644 ${./tests/fixtures/import/home/.librewolf/wxyz.default/places.sqlite} {lw}/wxyz.default/places.sqlite"))
          before = client.succeed(f"sha256sum {lw}/wxyz.default/places.sqlite")
          page("hints.html", "HINTS-READY")
          for attempt in range(2):
              key("ctrl+l")
              client.succeed(as_alice("xdotool type --delay 20 vwb:import"))
              key("Return")
              wait_title("Import (1)")
              if attempt == 0:
                  client.screenshot("import")
              # The page's only control is the profile's Import button.
              key("Tab")
              key("Return")
              wait_title("Imported: 2 bookmarks, 2 visits" if attempt == 0 else "Imported: 0 bookmarks, 0 visits")
          client.succeed(f"grep -q 'import from LibreWolf: default: 2 bookmarks, 3 folders, 2 visits added' {vwb_log}")
          assert as_alice_sql("select count(*) from bookmarks where url in ('https://libre.test/', 'https://rust.test/book')") == "2"
          assert as_alice_sql("select count(*) from visits where url in ('https://libre.test/', 'https://rust.test/book')") == "2"
          assert client.succeed(f"sha256sum {lw}/wxyz.default/places.sqlite") == before
          client.fail("ls -d /tmp/vwebbrowser-import-*")
          close_and_wait("Imported")
          as_alice_sql("delete from bookmarks where url in ('https://libre.test/', 'https://rust.test/book')")
          as_alice_sql("delete from visits where url in ('https://libre.test/', 'https://rust.test/book')")
          as_alice_sql("delete from folders where name in ('LibreWolf', 'Bookmarks Toolbar', 'Bookmarks Menu')")
          client.succeed(f"rm -rf {lw}")

      with subtest("Ctrl+Shift+P: the palette finds an action by fuzzy letters and Enter runs it"):
          page("hints.html", "HINTS-READY")
          key("ctrl+shift+p")
          client.sleep(1)
          client.succeed(as_alice("xdotool type --delay 40 dwnlds"))
          client.sleep(1)
          client.screenshot("palette")
          key("Return")
          retry(lambda _last: title().startswith("Downloads ("), 60)
          close_and_wait("Downloads")

      with subtest("Ctrl+Shift+A: tab search lists the open tabs alone; typing filters by title, Enter selects the tab (#506)"):
          page("hints.html", "HINTS-READY")
          key("ctrl+t")
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 https://${host}/home.html"))
          key("Return")
          wait_title("HOME-OK")
          key("ctrl+shift+a")
          client.sleep(1)
          client.succeed(as_alice("xdotool type --delay 40 hintsready"))
          client.sleep(1)
          client.screenshot("tab-search")
          key("Return")
          wait_title("HINTS-READY")
          close_and_wait("HINTS-READY")

      def double_click_sidebar(y: str) -> None:
          # x 100 is inside the 260 px sidebar, left of a row's close button.
          client.succeed(as_alice(
              "sh -c 'eval $(xdotool getactivewindow getwindowgeometry --shell);"
              f" xdotool mousemove --window $WINDOW 100 {y} click --repeat 2 --delay 120 1'"
          ))

      with subtest("a double-click on the sidebar's empty space opens a new tab as Ctrl+T does; on a row it does not (#626)"):
          as_alice_sql("delete from session_tabs")
          # The homepage (gone since the keymap subtest) so the new tab shows.
          client.succeed(
              f"printf '%s\\n' 'homepage = \"https://${host}/home.html\"' > {user_cfg}"
              f" && chown alice: {user_cfg}"
          )
          page("hints.html", "HINTS-READY")
          # On the only row (the first, at the top): selected as before, no tab.
          double_click_sidebar("22")
          client.sleep(3)
          assert title() == "HINTS-READY", title()
          # Below the rows: a new tab on the homepage, selected.
          double_click_sidebar("$((HEIGHT - 80))")
          wait_title("HOME-OK")
          client.screenshot("sidebar-new-tab")
          close_and_wait("HOME-OK")
          # Exactly one tab was opened: the session holds two.
          assert as_alice_sql("select count(*) from session_tabs") == "2", as_alice_sql("select url from session_tabs")
          client.succeed(f"rm -f {user_cfg}")

      with subtest("a middle-clicked link opens a background child tab; a middle-click on a sidebar row closes its tab (#632)"):
          page("middle.html", "MIDDLE-READY")
          # middle.html is one page-wide link to home.html (HOME-OK).
          client.succeed(as_alice(
              "sh -c 'eval $(xdotool getactivewindow getwindowgeometry --shell);"
              " xdotool mousemove --window $WINDOW $((WIDTH * 3 / 4)) $((HEIGHT * 2 / 3)) click 2'"
          ))
          wait_logged("tab 1: link opened in background child 2")
          # The opener stays selected; Ctrl+Tab reaches the child, and back.
          client.sleep(2)
          assert title() == "MIDDLE-READY", title()
          key("ctrl+Tab")
          wait_title("HOME-OK")
          key("ctrl+Tab")
          wait_title("MIDDLE-READY")
          client.screenshot("middle-click-child")
          # A middle-click on the opener's row (the first) closes it: its
          # child takes its place and the selection.
          client.succeed(as_alice(
              "sh -c 'eval $(xdotool getactivewindow getwindowgeometry --shell);"
              " xdotool mousemove --window $WINDOW 100 22 click 2'"
          ))
          wait_title("HOME-OK")
          client.screenshot("middle-click-row")
          close_and_wait("HOME-OK")
          assert as_alice_sql("select count(*) from session_tabs") == "1", as_alice_sql("select url from session_tabs")

      pins_query = "select pos, ifnull(parent_pos, '-'), pinned, url from session_tabs order by pos"

      with subtest("pinned tabs: Ctrl+Shift+K pins a child tab first; after a restart it is still first and pinned; the row menu opens on a right-click (#634)"):
          page("middle.html", "MIDDLE-READY")
          # A background child (tab 2, home.html), then selected and pinned.
          client.succeed(as_alice(
              "sh -c 'eval $(xdotool getactivewindow getwindowgeometry --shell);"
              " xdotool mousemove --window $WINDOW $((WIDTH * 3 / 4)) $((HEIGHT * 2 / 3)) click 2'"
          ))
          wait_logged("tab 1: link opened in background child 2")
          key("ctrl+Tab")
          wait_title("HOME-OK")
          key("ctrl+shift+k")
          wait_logged("tab #2: pinned")
          client.sleep(1)
          client.screenshot("pinned-tab")
          close_and_wait("HOME-OK")
          saved = as_alice_sql(pins_query)
          assert saved == "\n".join([
              "0|-|1|https://${host}/home.html",
              "1|-|0|https://${host}/middle.html",
          ]), f"saved:\n{saved}"
          # The restart restores the pinned tab first (tab 1 now), pinned.
          client.succeed(as_alice("${launch} >/dev/null 2>&1 &"))
          wait_title("HOME-OK")
          key("ctrl+9")
          wait_title("MIDDLE-READY")
          key("ctrl+1")
          wait_title("HOME-OK")
          # A right-click on the first row opens its menu (Unpin tab).
          client.succeed(as_alice(
              "sh -c 'eval $(xdotool getactivewindow getwindowgeometry --shell);"
              " xdotool mousemove --window $WINDOW 100 22 click 3'"
          ))
          client.sleep(1)
          client.screenshot("pinned-row-menu")
          key("Escape")
          # Still pinned after the restart: the key now unpins it.
          key("ctrl+shift+k")
          wait_logged("tab #1: unpinned")
          close_and_wait("HOME-OK")
          assert as_alice_sql("select count(*) from session_tabs where pinned = 1") == "0", as_alice_sql(pins_query)

      def work_tabs() -> int:
          return int(client.succeed(f"grep -c 'opened in container work' {vwb_log} || true").strip() or "0")

      def work_cookies() -> str:
          return client.succeed(as_alice("sqlite3 /home/alice/.local/share/vwebbrowser/containers/work/cookies.sqlite \"select count(*) from moz_cookies where name = 'vwb'\"")).strip()

      def go(address: str, token: str) -> None:
          key("ctrl+l")
          client.succeed(as_alice(f"xdotool type --delay 20 '{address}'"))
          key("Return")
          wait_title(token, timeout=60)

      with subtest("clear browsing data: the last hour with every box empties the history, the cookies and storage of Default and Work, the downloads list and the permissions; an older visit and the bookmarks stay (#636)"):
          # In range: the earlier subtests' visits, downloads and remembered
          # permission (however long the run took). Out of range: a visit
          # from 2020.
          as_alice_sql("update visits set visited_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')")
          as_alice_sql("insert into visits (url, title, visited_at) values ('https://old.test/', 'OLD-VISIT', '2020-01-01T00:00:00.000Z')")
          as_alice_sql("update downloads set started_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')")
          as_alice_sql("update site_settings set updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') where json like '%notifications%'")
          assert as_alice_sql("select count(*) from downloads") != "0"
          assert as_alice_sql("select count(*) from site_settings where json like '%notifications%'") != "0"
          bookmarks_before = as_alice_sql("select count(*) from bookmarks")
          # A cookie and storage in Default, then in a new tab in Work.
          page("cookie.html?set", "COOKIE-SET")
          tabs_in_work = work_tabs()
          key("ctrl+shift+p")
          client.sleep(1)
          client.succeed(as_alice("xdotool type --delay 40 'new tab in work'"))
          client.sleep(1)
          key("Return")
          retry(lambda _last: work_tabs() > tabs_in_work, 60)
          go("https://${host}/cookie.html?set", "COOKIE-SET")
          client.wait_until_succeeds(as_alice("test $(sqlite3 /home/alice/.local/share/vwebbrowser/containers/work/cookies.sqlite \"select count(*) from moz_cookies where name = 'vwb'\") -ge 1"), timeout=60)
          assert int(as_alice_sql("select count(*) from visits where url like '%cookie.html%'")) >= 2
          # Ctrl+Shift+Delete opens the form; the same form with every box
          # ticked comes from its address, and Return submits it (the button
          # has the focus).
          key("ctrl+shift+Delete")
          wait_title("Clear browsing data", timeout=60)
          go("vwb:clear?range=hour&history=on&cookies=on&cache=on&downloads=on&permissions=on", "Clear browsing data")
          client.sleep(2)

          def submitted(_last: bool) -> bool:
              if title() == "Clear browsing data: cleared":
                  return True
              key("Return")
              client.sleep(3)
              return title() == "Clear browsing data: cleared"

          with client.nested("submitting vwb:clear"):
              try:
                  retry(submitted, 60)
              except Exception:
                  client.execute(f"tail -n 30 {vwb_log} >&2; tail -n 30 /tmp/vwb.log >&2")
                  raise
          client.screenshot("clear-data")
          wait_logged("Cleared browsing history, cookies and site data, cached images and files, the downloads list and remembered site permissions from the last hour.")
          assert as_alice_sql("select count(*) from visits where url like '%cookie.html%'") == "0"
          assert as_alice_sql("select count(*) from visits where title = 'OLD-VISIT'") == "1"
          assert as_alice_sql("select count(*) from downloads") == "0"
          assert as_alice_sql("select count(*) from site_settings where json like '%notifications%'") == "0"
          assert as_alice_sql("select count(*) from bookmarks") == bookmarks_before
          retry(lambda _last: work_cookies() == "0", 30)
          go("vwb:history?q=cookie", "History: cookie (0)")
          # The open tabs keep working, and neither container's page finds
          # its cookie or storage now.
          key("ctrl+1")
          client.sleep(1)
          go("https://${host}/cookie.html", "COOKIE-NONE")
          key("ctrl+2")
          client.sleep(1)
          go("https://${host}/cookie.html", "COOKIE-NONE")
          assert work_cookies() == "0"
          close_and_wait("COOKIE-NONE")

      def hint_lines() -> int:
          return int(client.succeed(f"grep -c 'link hints: 2 links' {vwb_log} || true").strip() or "0")

      # hints.html logs every keydown it sees into its title (HINTS-<keys>).
      # F reaches the page first (so a text field keeps its letters); the
      # keys after it are the hints', never the page's.
      with subtest("link hints: F labels the links; Escape cancels unseen by the page; a label follows its link; Shift+F opens a background child"):
          page("hints.html", "HINTS-READY")
          click_page()
          seen = hint_lines()
          key("f")
          wait_title("HINTS-f")
          retry(lambda _last: hint_lines() > seen, 30)
          key("Escape")
          client.sleep(1)
          key("x")
          wait_title("HINTS-fx")
          key("f")
          wait_title("HINTS-fxf")
          retry(lambda _last: hint_lines() > seen + 1, 30)
          client.screenshot("hints")
          key("s")
          wait_title("HOME-OK", timeout=60)
          close_and_wait("HOME-OK")
          page("hints.html", "HINTS-READY")
          click_page()
          seen = hint_lines()
          key("shift+f")
          wait_title("HINTS-ShiftF")
          retry(lambda _last: hint_lines() > seen, 30)
          key("a")
          client.sleep(2)
          assert title() == "HINTS-ShiftF", title()
          key("ctrl+Tab")
          wait_title("BM-1", timeout=60)
          close_and_wait("BM-1")

      with subtest("single instance: a second vwebbrowser opens its address as a tab in the running one and exits 0; --new-window opens a window (#502)"):
          page("index.html", "INDEX-HTTPS-0")
          client.succeed(as_alice("sh -c '${remote} https://${host}/nojs.html; echo $? > /tmp/vwb-remote.exit'"))
          assert client.succeed("cat /tmp/vwb-remote.exit").strip() == "0"
          wait_title("JS-ON")
          client.wait_until_succeeds(f"grep -q 'remote open: 1 tab(s) in window 1' {vwb_log}", timeout=30)
          # the first instance is still the one running
          client.fail("test -e /tmp/vwb.exit")
          client.succeed(as_alice("sh -c '${remote} --new-window https://${host}/hints.html; echo $? > /tmp/vwb-remote.exit'"))
          assert client.succeed("cat /tmp/vwb-remote.exit").strip() == "0"
          # icewm does not focus a window mapped with no startup token: the
          # new window is found by its title, not as the active one.
          client.wait_until_succeeds(as_alice("xdotool search --name '^HINTS-READY$'"), timeout=120)
          client.wait_until_succeeds(f"grep -q 'remote open: 1 tab(s) in window 2' {vwb_log}", timeout=30)
          assert window_named("JS-ON"), "window 1 is still there"
          client.screenshot("remote-open")
          client.succeed(as_alice("wmctrl -c HINTS-READY"))
          client.wait_until_fails(as_alice("xdotool search --name '^HINTS-READY$'"), timeout=30)
          close_and_wait("JS-ON")

      with subtest("beforeunload: Ctrl+W lets the page ask; Escape (stay) keeps the tab, past the 10 s watchdog"):
          page("unload.html", "UNLOAD-READY")
          click_page()
          wait_title("UNLOAD-ARMED")
          key("ctrl+w")
          client.wait_until_succeeds(f"grep -q 'its page asks before it goes' {vwb_log}", timeout=30)
          client.screenshot("beforeunload")
          key("Escape")
          client.sleep(12)
          assert title() == "UNLOAD-ARMED", title()
          client.fail("test -e /tmp/vwb.exit")
          client.fail(f"grep -q 'did not answer its close' {vwb_log}")
          close_and_wait("UNLOAD-ARMED")

      # WebKit gives up on an unresponsive beforeunload itself (before the
      # program's 10 s watchdog, which the app tests cover on virtual time),
      # so this checks the outcome: the hung page goes in time, exit 0.
      with subtest("a page whose beforeunload hangs is closed within 10 s; the last tab closing exits 0"):
          page("unload.html?hang", "UNLOAD-READY")
          # WebKit runs beforeunload only for a page the user interacted with.
          click_page()
          wait_title("UNLOAD-ARMED")
          key("ctrl+w")
          # 10 s for the close, then clear-on-exit's own 5 s bound (the web
          # process is still spinning), and slack.
          client.wait_for_file("/tmp/vwb.exit", timeout=25)
          assert client.succeed("cat /tmp/vwb.exit").strip() == "0"

      # Per-container proxies (#508): nginx's access log names the address
      # each request came from: the proxy's (this server's own) for the
      # Tunnel tab, the client's for Default, before and after Tunnel's
      # proxy was in use. The proxy's log shows the Tunnel connection only.
      def remotes(tag: str) -> set[str]:
          log = server.succeed("cat /var/log/nginx/access.log")
          return {l.split()[0] for l in log.splitlines() if f"via={tag} " in l}

      with subtest("proxies: a tab in Tunnel goes through its SOCKS proxy; Default's tabs connect directly (#508)"):
          server_addrs = set(server.succeed("ip -o addr show | awk '{print $4}' | cut -d/ -f1").split())
          # No earlier subtest (all Default, Work or private) used the proxy.
          assert "connected to" not in server.succeed("journalctl -u vwb-socks -o cat"), "the proxy was used before"
          as_alice_sql("delete from session_tabs")
          page("hints.html?via=before", "HINTS-READY")
          key("ctrl+shift+p")
          client.sleep(1)
          client.succeed(as_alice("xdotool type --delay 40 'new tab in tunnel'"))
          client.sleep(1)
          key("Return")
          wait_logged("opened in container tunnel")
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 'https://${host}/hints.html?via=tunnel'"))
          key("Return")
          retry(lambda _last: remotes("tunnel") != set(), 60)
          wait_title("HINTS-READY", timeout=60)
          client.screenshot("proxies")
          key("ctrl+Tab")
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 'https://${host}/hints.html?via=after'"))
          key("Return")
          retry(lambda _last: remotes("after") != set(), 60)
          socks = server.succeed("journalctl -u vwb-socks -o cat")
          print(f"proxy log:\n{socks}")
          print({tag: remotes(tag) for tag in ["before", "tunnel", "after"]})
          assert remotes("tunnel") <= server_addrs, remotes("tunnel")
          assert not (remotes("before") | remotes("after")) & server_addrs, (remotes("before"), remotes("after"))
          assert "connected to" in socks, socks
          wait_title("HINTS-READY", timeout=60)
          close_and_wait("HINTS-READY")
          as_alice_sql("delete from session_tabs")

      # The same for an HTTP proxy (#707): Relay's tab CONNECTs through
      # tinyproxy; with tinyproxy stopped, its load fails, never direct.
      def httpproxy_log() -> str:
          return server.succeed("journalctl -u vwb-httpproxy -o cat")

      with subtest("proxies: a tab in Relay goes through its HTTP proxy, Default's does not; with the proxy down Relay fails closed (#707)"):
          assert "CONNECT" not in httpproxy_log(), "the HTTP proxy was used before"
          page("hints.html?via=plain", "HINTS-READY")
          remotes_plain = remotes("plain")
          assert remotes_plain and not remotes_plain & server_addrs, remotes_plain
          assert "CONNECT" not in httpproxy_log(), "Default's tab used the HTTP proxy"
          key("ctrl+shift+p")
          client.sleep(1)
          client.succeed(as_alice("xdotool type --delay 40 'new tab in relay'"))
          client.sleep(1)
          key("Return")
          wait_logged("opened in container relay")
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 'https://${host}/hints.html?via=relay'"))
          key("Return")
          retry(lambda _last: remotes("relay") != set(), 60)
          wait_title("HINTS-READY", timeout=60)
          relayed = httpproxy_log()
          print(f"HTTP proxy log:\n{relayed}")
          assert remotes("relay") <= server_addrs, remotes("relay")
          assert "CONNECT ${host}:443" in relayed, relayed
          server.systemctl("stop vwb-httpproxy.service")
          server.wait_for_closed_port(3128)
          key("ctrl+l")
          client.succeed(as_alice("xdotool type --delay 20 'https://${host}/hints.html?via=down'"))
          key("Return")
          retry(lambda _last: title() in ("Can't reach ${host}", "Loading ${host} was interrupted"), 60)
          client.screenshot("httpproxy-down")
          assert remotes("down") == set(), remotes("down")
          # Both failure titles name the host; wmctrl matches a substring.
          close_and_wait("${host}")
          as_alice_sql("delete from session_tabs")
    '';
  }
