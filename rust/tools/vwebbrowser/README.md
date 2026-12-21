# vwebbrowser

A minimal WebKitGTK 6.0 browser with a tree of tabs. The program is an
id_effect value written in Voltaic (`src/*.vlt`). The only Rust is the GTK edge
(`src/gtk_edge.rs`, `src/gtk_edge/`, `src/main.rs`). Plain GTK4, no libadwaita.

Since 0.2.0 it is drakkar's default browser. `features/network/vwebbrowser`
installs it (drakkar only), and `features.network.vwebbrowser.default = true;`
makes it the xdg default for `text/html`, `application/xhtml+xml`, `http` and
`https`. The system's `/etc/xdg/mimeapps.list` and `BROWSER` are set. Per user,
on every switch, a link `~/.config/gnome-mimeapps.list` (and
`hyprland-mimeapps.list`) to `/etc/xdg/vwebbrowser/mimeapps.list` outranks the
user's own `mimeapps.list` without editing it. LibreWolf stays installed.

The app id is `io.github.Industrial.vwebbrowser` (GApplication, Wayland app id
and X11 WM class), and the desktop entry is named after it:
`io.github.Industrial.vwebbrowser.desktop` (until 0.3.0 the id was
`org.industrial.vwebbrowser` and the entry `vwebbrowser.desktop`).

**Rollback:** remove the one `features.network.vwebbrowser.default` line from
`hosts/drakkar/configuration.nix`. On the next deploy the links are removed
and the user's own choice (LibreWolf) is the default again.

## Features (0.5.1)

New in 0.5.1:

- Sign-in with USB security keys (WebAuthn: FIDO2 and U2F), with the
  browser as the client, since WebKitGTK has none (#819).

New in 0.5.0, from the gap list (#628):

- A shortcut cheat sheet, `vwb:shortcuts` (Ctrl+?), generated from the
  keymap in effect, remaps included (#630).
- Mute a tab (Ctrl+M, or the speaker in its sidebar row), which also shows
  which tabs play audio (#631).
- Middle-click a link for a background child tab, or a sidebar row to close
  it, and a link context menu: open in a child tab, in a container, in a
  private window (#632).
- The mouse's back and forward buttons, and touchpad swipe and pinch
  gestures (#633).
- Pinned tabs, first in the tree and never unloaded (Ctrl+Shift+K, or the
  row's right-click menu; see [Pinned tabs](#pinned-tabs)) (#634).
- Search keywords: several search engines, each with a keyword (`ddg foo`),
  managed on `vwb:settings` (#635).
- Clear browsing data by time range (Ctrl+Shift+Delete, `vwb:clear`; see
  [Clear browsing data](#clear-browsing-data)) (#636).

New in 0.4.2: the address bar's suggestions hang from the bar at exactly its
width, a double-click on the sidebar's empty space opens a new tab, and the
sidebar's tab filter field is gone (tab search is Ctrl+Shift+A).

New in 0.4.1: YouTube's ads are blocked. uBlock Origin's own filter lists
(uAssets) ship beside EasyList and EasyPrivacy, only they may use uBlock
Origin's trusted scriptlets, and a weekly pull request keeps them fresh (see
[Ad and tracker blocking](#ad-and-tracker-blocking)).


New in 0.4.0, "reading and routing":

- Reader view: an article alone, in a child tab (`vwb:reader`, Ctrl+Alt+R;
  see [Reader view](#reader-view)).
- Tab search (Ctrl+Shift+A) over the open tabs of every window.
- PDFs shown in the tab (WebKit's PDF.js), Ctrl+S to save the page and
  Ctrl+Shift+E to open it with the desktop's handler; `pdf_inline = false`
  downloads them instead.
- A proxy per container (HTTP or SOCKS, or none), validated, never
  falling back to a direct connection (see [Proxies](#proxies)).

New in 0.3.0, "usable by others":

- A Flatpak, `io.github.Industrial.vwebbrowser` (see [Flatpak](#flatpak)),
  and that app id for the GApplication and the desktop entry.
- Single instance and remote control (a second `vwebbrowser URL` opens a tab in the running one, `--new-window`), multiple windows
  and private windows, containers with their own cookie jars.
- The settings page (`vwb:settings`), remappable shortcuts, a command
  palette and keyboard link hints.
- Automatic unloading of idle background tabs.
- Scriptlet and procedural cosmetic filters (uBlock Origin's scriptlets),
  dark mode for websites, user scripts and styles, spell checking.
- Import of bookmarks and history from Firefox and Chrome.
- HTTP sign-in credentials kept off disk, and the TLS first-load retry no
  longer hangs.

Since 0.1.0 and 0.2.0:

- A tree of tabs: child tabs for `target=_blank`, drag and drop, folding,
  reopen closed tab, and session restore with lazy loading.
- Keyboard first: one keymap table (see [Shortcuts](#shortcuts)), find in
  page, zoom per site, print, view source, fullscreen and the inspector.
- History, bookmarks with folders, downloads, and address-bar suggestions by
  frecency.
- Privacy: ad and tracker blocking (EasyList and EasyPrivacy), HTTPS-only,
  third-party cookies blocked, clear on exit except kept sites, a site panel,
  and permission prompts remembered per site.
- Error, TLS and sign-in pages; no extensions and no saved passwords (owner
  ruling).
- No network traffic of its own beyond the pages you open (the egress VM
  test).

## Usage

```
vwebbrowser [--new-window] [URL...]
```

With no URL it opens the homepage (or the saved session); with several, each
in a tab of its own. The address bar takes a URL (`https`,
`http`, `file`, `about` and the browser's own `vwb:` pages are allowed; a bare
host such as `example.org` or `localhost:8080` gets `https://`) or a search.
`<keyword> <words>` searches the engine with that keyword (`wp rust` searches
Wikipedia; see [Search engines](#search-engines)).

Links that open a new window (`target=_blank`, `window.open`) open a **child
tab** of the page that opened them, in the background, and so does a
middle-click on any web link. A link's right-click menu adds **Open Link in
Child Tab**, **Open Link in Container** (one item per container, Default
first, when containers are configured and the window is not private) and
**Open Link in Private Window** (the private window that is open, else a new
one) above WebKit's own items, which stay (Copy Link Address among them). A
middle-click on a sidebar row closes that tab. The sidebar shows the
tree. Drag a tab onto another to make it that tab's last child (with its own
children), or between two to reorder; dropping below the rows makes it the
last top-level tab, and a tab cannot go under its own descendants. Branches
fold and unfold with the row's expander. A double-click on the sidebar's
empty space, below the rows, opens a new tab, as Ctrl+T does. Back and
Forward are enabled only while the selected tab has history.

Closing a tab promotes its children in its place. Closing runs the page's
`beforeunload` handler first: a page that asks shows WebKit's leave-page
dialog, and staying keeps the tab. A page that neither closes nor asks within
10 seconds is closed anyway. Closing the last tab, or the window, exits 0. A
usage error exits 2, and a failure exits 1.

**One instance.** While vwebbrowser runs, running it again (or `xdg-open` a
link from another app, when it is the default browser) opens each URL as a
new, selected tab in the running browser's focused window and raises that
window; `--new-window` opens them in a new window instead, and no URL opens
the homepage. The second process exits 0 once the running one has the URLs
(1 if it is closing; a usage error is still 2, before it asks). Private
windows never receive them: they go to a normal window, or to a new one.
This is GApplication uniqueness on the session bus (the name is the app id,
`io.github.Industrial.vwebbrowser`). With no session bus every run is a
browser of its own.

## Shortcuts

Every window-wide shortcut comes from one keymap table, `src/keymap.vlt`;
a test checks this table against it. Most keys reach the browser before the
page, so a page cannot take them (Ctrl+F opens the find bar on pages that
bind Ctrl+F too). Ctrl+H, Ctrl+D, Ctrl+Shift+O, Ctrl+J, Ctrl+P, Ctrl+U and
Ctrl+I go to the page first, because web editors use them for their own
work.

| Keys | Action |
|---|---|
| Ctrl+T | New tab |
| Ctrl+W | Close tab (a window closes with its last tab, the browser with its last window) |
| Ctrl+Shift+T | Reopen the last closed tab, in its old place |
| Ctrl+N | New window |
| Ctrl+Shift+N | New private window (no history, cookies, downloads list or saved session) |
| Ctrl+L | Focus the address bar |
| F5, Ctrl+R | Reload |
| Alt+Left | Back |
| Alt+Right | Forward |
| Alt+Home | The homepage, in the selected tab |
| Ctrl+Tab, Ctrl+PgDn | Next tab, depth-first through the tree (the last wraps to the first) |
| Ctrl+Shift+Tab, Ctrl+PgUp | Previous tab (the first wraps to the last) |
| Ctrl+1, Ctrl+2, Ctrl+3, Ctrl+4, Ctrl+5, Ctrl+6, Ctrl+7, Ctrl+8 | The 1st to 8th tab in tree order |
| Ctrl+9 | The last tab |
| Ctrl+M | Mute or unmute the selected tab (the speaker in its sidebar row does the same) |
| Ctrl+Shift+K | Pin or unpin the selected tab (Pin tab / Unpin tab in its sidebar row's right-click menu do the same) |
| Ctrl+H | History (`vwb:history`) |
| Ctrl+D | Bookmark the page, or edit its bookmark (the star does the same) |
| Ctrl+Shift+O | Bookmarks (`vwb:bookmarks`) |
| Ctrl+J | Downloads (`vwb:downloads`) |
| Ctrl+Shift+Delete | Clear browsing data: history, cookies and site data, cache, the downloads list or permissions, by time range (`vwb:clear`) |
| Ctrl+F | Find in page (Enter: next, Shift+Enter: previous, Escape closes) |
| F3 | Next match (opens the find bar when it is closed) |
| Shift+F3 | Previous match |
| Ctrl+plus | Zoom in, remembered per site (Ctrl+= too) |
| Ctrl+minus | Zoom out |
| Ctrl+0 | Zoom back to 100% |
| Ctrl+P | Print |
| Ctrl+U | View the page's source (`vwb:source?tab=N`, a child tab) |
| Ctrl+Alt+R | The page's article alone, in reader view (`vwb:reader?tab=N`, a child tab), when the reader button shows |
| Ctrl+S | Save the page's address (a PDF shown in the tab, an image) to the download folder |
| Ctrl+Shift+E | Open the page's address (a PDF) in another program: saved to the download folder, then opened with the desktop's handler |
| Ctrl+I | The site panel (the button left of the address bar does the same) |
| F11 | Fullscreen (Escape or F11 leaves; a page's own fullscreen hides the toolbar and sidebar too) |
| F12 | Open or close the inspector (developer extras are turned on for it) |
| Escape | Leave the window's fullscreen; else, while the page loads and has the keyboard, stop it; else close the find bar or a popover |
| Alt+A | Permission bar: Allow |
| Alt+D | Permission bar: Deny |
| Alt+R | Permission bar: Remember for this site |
| Ctrl+Shift+P | Command palette: every shortcut's action, the open tabs, bookmarks and history, fuzzy-filtered |
| Ctrl+Shift+A | Tab search: the palette over the open tabs of every window, by title or address |
| Ctrl+? | Shortcuts: every shortcut in effect, your remaps included (`vwb:shortcuts`; Ctrl+Shift+/ on a US keyboard) |
| F | Link hints: type a link's label to follow it (Escape cancels) |
| Shift+F | Link hints: the link opens as a background child tab |

In the address bar, Up and Down move through the suggestions. Enter opens
the selected suggestion, or else what was typed. Escape closes the
suggestions and restores the page's address.

### Remapping shortcuts

A `[keys]` table in `config.toml` (or the "Keyboard shortcuts" section of
`vwb:settings`) gives an action its own keys, replacing its defaults:

```toml
[keys]
new_tab = ["Ctrl+Y"]
reload = ["F5", "Ctrl+Shift+R"]
print = []            # no key at all
```

An accelerator is Ctrl (or Control), Shift and Alt, then one key: a letter
or digit (either case), F1 to F24, PgUp, PgDn, or a GDK key name (`Left`,
`Home`, `Page_Up`, `plus`, `minus`, `equal`, `Escape`, `Tab`, `space`, ...),
spelled in any case; `?` is `question`. `vwb:shortcuts` (Ctrl+?) lists the
keys in effect, grouped, with each action's name. Each file's entries win
over the earlier files' per action, as other settings do; an action set in
`/etc/xdg` is managed by the system and read-only on `vwb:settings`.

The table is checked when it is read and when `vwb:settings` saves it: an
unknown action, an accelerator that is not one, a key that types a
character without Ctrl or Alt on an action the browser takes before the page,
and a key bound to two actions are errors. A table with any error is not
applied: the default keys stay, the log says why, and `vwb:settings` shows
each error on its action (a save with an error writes nothing). A saved
change applies at once, without a restart.

The actions, in the table's order: `new_tab`, `close_tab`,
`reopen_closed`, `new_window`, `new_private_window`, `focus_address`, `reload`, `back`, `forward`, `home`,
`next_tab`, `prev_tab`, `select_tab_1`, `select_tab_2`, `select_tab_3`,
`select_tab_4`, `select_tab_5`, `select_tab_6`, `select_tab_7`,
`select_tab_8`, `select_last`, `mute`, `pin`, `history`, `bookmark`, `bookmarks`,
`downloads`, `clear_data`, `find`, `find_next`, `find_prev`, `zoom_in`, `zoom_out`,
`zoom_reset`, `print`, `source`, `reader`, `download_page`,
`open_externally`, `site_panel`, `fullscreen`, `inspector`,
`escape`, `allow`, `deny`, `remember`, `palette`, `tab_search`, `shortcuts`, `hints`, `hints_child`.
The table above lists the defaults. Link hints (`hints`, `hints_child`) take
every key while their labels show, whatever the hint keys are.

## Page tools

Zoom is stored per host in `site_settings.zoom` and applied to every load
that commits on that host (and at once to every open tab on it); a page with
no host (`about:`, `file:`) zooms alone and is not remembered. View source
shows the tab's main resource as WebKit has it, escaped, one numbered line per
row (at most 2 MB). The find bar, printing, fullscreen and the inspector stay
in the window (`src/gtk_edge/pagetools.rs`); zoom and view source go through
the program (`src/pagetools.vlt`).

## Mouse and touchpad

- The mouse's side buttons go back (button 8) and forward (button 9) in the
  selected tab, anywhere in the window. They never reach the page; every
  other button does as before.
- A two-finger horizontal swipe on a touchpad goes back or forward: WebKit's
  own gesture (`enable-back-forward-navigation-gestures`, on for every view),
  with the previous page sliding in under the finger.
- Pinch zooms the page visually, as WebKit does by itself: the page is
  magnified like a picture and its layout stays. It is not the per-site
  zoom (Ctrl+plus): pinching stores nothing, and the next load starts at the
  site's stored zoom again.

## Reader view

When an http(s) page finishes loading, Mozilla's Readability.js
(`isProbablyReaderable`) decides whether it has an article. If it does, the
reader button shows next to the star. The button, or Ctrl+Alt+R while it
shows, opens `vwb:reader?tab=N` as a child tab: the article's title, byline
and text in the browser's own type, with a link back to the page.
Readability runs on a copy of the page in its own script world
(`vwebbrowser-reader`), which the page's scripts cannot see. Each run is a
single call, so nothing is kept between calls (`src/gtk_edge/reader.rs`).

The article is the page's markup, so it is not trusted. It reaches the
program as a tree of plain data, never as HTML, and `src/reader.vlt` builds
it again from an allow-list of text elements. Links are kept only for http(s)
addresses, and images only when inline (`data:`); a remote image shows its
alt text. Scripts, styles, frames, forms, event handlers and every other
attribute are dropped. The page is sent with the internal pages' CSP, which
allows no script at all.

Readability.js 0.6.0 is vendored in `src/readability/` (Apache-2.0, its
`LICENSE.md` beside it) and embedded in the binary, so it is never fetched.
`default.nix` pins its version and the files' SHA-256, and
`default.assay.nix` checks them.

## Permissions

A page asking for the camera, the microphone, the location, notifications or
the clipboard gets an inline bar above the view: Allow (Alt+A), Deny (Alt+D),
and "Remember for this site" (Alt+R). Nothing is granted until it is answered,
and a request still waiting when the tab navigates or closes is denied. A
remembered answer is stored per host in `site_settings.permissions`
(`{"camera": false, "notifications": true, …}`) and applies with no bar,
also after a restart; a page with no host (`file:`, `about:`) is always
asked. Other WebKit requests (device info, media keys, pointer lock, website
data access, XR) are denied without asking. Allowed notifications show as
desktop notifications. Location needs GeoClue:
`features.network.vwebbrowser.geolocation = true;` (off by default).
`src/permissions.vlt` decides; `src/gtk_edge/permissions.rs` holds the
requests and draws the bar.

## Site panel

The button left of the address bar (its lock shows HTTPS) or Ctrl+I opens
the panel for the selected tab's site:

- the connection (encrypted, not encrypted, a file, a browser page; "Not
  secure" for a certificate accepted with Proceed or http allowed by the
  HTTPS-only page);
- JavaScript on/off for the site (`site_settings.javascript`): each web view
  has its own WebKit settings, set for the target's site before every
  navigation, so the switch holds across tabs and restarts;
- ad and tracker blocking, the same stored switch as the shield;
- "Force dark mode" (`site_settings.force_dark`, off): see [Dark mode](#dark-mode);
- "Keep me logged in" (`site_settings.keep_logged_in`): its data survives
  [Clear on exit](#clear-on-exit);
- the third-party cookie rule, which is global: `block_third_party_cookies`
  (default on) plus Intelligent Tracking Prevention. WebKitGTK sets the
  cookie policy per session, so there is no per-site exception;
- "Clear site data": WebKit's cookies, storage and caches for the site (and
  the hosts under its domain), then the site's open tabs reload;
- the remembered permissions, each with Revoke: the next request asks again.

A changed switch is stored for the host, and every open tab on it reloads.
A page with no site (`about:`, `file:`, `vwb:`) has no switches.
`src/sitepanel.vlt` decides; `src/gtk_edge/sitepanel.rs` draws the panel.

## Configuration

Settings are read from these sources, lowest priority first:

1. compiled-in defaults
2. `<dir>/vwebbrowser/config.toml` for every `$XDG_CONFIG_DIRS` entry (default `/etc/xdg`)
3. `$XDG_CONFIG_HOME/vwebbrowser/config.toml` (default `~/.config`)
4. environment variables

| Key | Env var | Default |
|---|---|---|
| `homepage` | `VWEBBROWSER_HOMEPAGE` | `about:blank` |
| `search_template` | `VWEBBROWSER_SEARCH_TEMPLATE` | `https://duckduckgo.com/?q={query}` |
| `hardware_acceleration` | `VWEBBROWSER_HARDWARE_ACCELERATION` | `always` (`always` or `never`) |
| `developer_extras` | `VWEBBROWSER_DEVELOPER_EXTRAS` | `false` |
| `download_dir` | `VWEBBROWSER_DOWNLOAD_DIR` | the XDG download directory, else `~/Downloads` (absolute) |
| `download_ask` | `VWEBBROWSER_DOWNLOAD_ASK` | `false` (`true`: ask where to save each download) |
| `pdf_inline` | `VWEBBROWSER_PDF_INLINE` | `true` (a PDF opens in WebKit's built-in viewer; `false`: it downloads; see [PDFs](#pdfs)) |
| `block_third_party_cookies` | `VWEBBROWSER_BLOCK_THIRD_PARTY_COOKIES` | `true` (every site; tracking prevention is on regardless) |
| `https_only` | `VWEBBROWSER_HTTPS_ONLY` | `true` (plain http page loads go to https; see [HTTPS-only](#https-only)) |
| `clear_on_exit` | `VWEBBROWSER_CLEAR_ON_EXIT` | `true` (cookies, storage and caches go on exit, except kept sites; see [Clear on exit](#clear-on-exit)) |
| `unload_after_minutes` | `VWEBBROWSER_UNLOAD_AFTER_MINUTES` | `30` (a background tab idle this long is unloaded; `0`: never; see [Unloading idle tabs](#unloading-idle-tabs)) |
| `spell_check` | `VWEBBROWSER_SPELL_CHECK` | `true` (misspelled words in text fields are underlined; see [Spell checking](#spell-checking)) |
| `spell_languages` | `VWEBBROWSER_SPELL_LANGUAGES` | `["en_US"]` (hunspell dictionary names; the variable takes them comma- or space-separated) |
| `[[containers]]` | none | none (tables of `name`, `colour` and an optional `proxy`; see [Containers](#containers)) |
| `[[search_engines]]` | none | none (tables of `name`, `keyword` and `template`; see [Search engines](#search-engines)) |
| `default_search` | `VWEBBROWSER_DEFAULT_SEARCH` | none (an engine's keyword or name; none: `search_template`) |

`search_template` must contain `{query}`. A malformed file is an error that
names the file. On a host with `features.network.searx` enabled, the feature
module writes `/etc/xdg/vwebbrowser/config.toml` with the local SearXNG
(`http://localhost:4001/search?q={query}`). Otherwise the default is DuckDuckGo.
It also writes `https_only` and `clear_on_exit` from
`features.network.vwebbrowser.httpsOnly` and `.clearOnExit` (both default
`true`).

Set `hardware_acceleration = "never"` on a display without GL. With `always`,
pages render blank there.

With `never`, pages get no View Transitions API (`document.startViewTransition`).
WebKitGTK 2.54 aborts the web process when a page starts a view transition
without acceleration, and YouTube starts one on every watch page. It has no
switch for the API, so a script removes it from every page before the page's
own scripts run (`src/viewtransition.vlt`, #566). Sites check for it first
and go on without the animation.

### Search engines

```toml
default_search = "wp"

[[search_engines]]
name = "Wikipedia"
keyword = "wp"
template = "https://en.wikipedia.org/w/index.php?search={query}"
```

Typing a keyword, a space and words in the address bar searches that engine
for the words (`wp rust book`). A keyword is one word with no dot, colon or
slash, so an address is never read as one; keywords are unique in any case;
a template is an `http` or `https` address containing `{query}`. A later
source's engines are merged over the earlier ones by keyword, so the user
file adds to the system's and replaces one with the same keyword.
`default_search` picks the engine plain words search; without it,
`search_template` does. The suggestions' last row names the engine
("Search Wikipedia for …"). Nothing is sent to an engine while typing.

The feature module seeds `ddg` (DuckDuckGo) and `wp` (Wikipedia), and `sx`
(the local SearXNG, also the default) when `features.network.searx` is on.
vwb:settings edits your own engines (`keyword Name=template`, separated by
commas) and the default.

### The settings page

`vwb:settings` (type it in the address bar) edits every key above as a form
field and saves the user file, `$XDG_CONFIG_HOME/vwebbrowser/config.toml`.

- **Locked:** a key set by an `$XDG_CONFIG_DIRS` file (`/etc/xdg`, written by
  the NixOS feature) is read-only with "Managed by your system", and so is a
  key set by its environment variable. The page never writes a locked key, and
  saving removes a system-set key from the user file, so the system's value is
  the one in effect. A key added to the user file by hand still overrides
  `/etc/xdg` (the order above is unchanged) until the page saves it.
- **Safe writes:** an invalid field (a template without `{query}`, a relative
  download folder) shows its error and nothing is written. Otherwise the file
  is rendered, read back and resolved with every source, then written to a
  temporary file beside it and renamed over it. Values equal to the system or
  default ones are left out, so a later default still applies.
- **Applies at once:** homepage, search, HTTPS-only, third-party cookies,
  clear on exit, downloads and developer tools. Hardware acceleration applies
  after a restart, and the page says so.

The log is JSON lines in `$XDG_STATE_HOME/vwebbrowser/log` (default
`~/.local/state`). URLs are reduced
to their origin at info level.

State (site settings, downloads, history, the session and bookmarks) is a SQLite
database at `$XDG_DATA_HOME/vwebbrowser/state.db` (default `~/.local/share`),
migrated on start from `migrations/`. If it cannot be opened, the browser
warns in the log and keeps state in memory for that run.

## Ad and tracker blocking

Blocking is on by default, with EasyList, EasyPrivacy and uBlock Origin's own
lists ("uBlock filters", its quick fixes, unbreak and privacy lists, from the
uAssets repository) as WebKit content
filters. EasyList has next to nothing for YouTube, whose ads come from its
own servers: uBlock Origin's lists remove them from the player response
with scriptlets (`set`, `json-prune-fetch-response`, `trusted-*`). The lists
are pinned (the root flake's `vwebbrowser-easylist` and
`vwebbrowser-uassets` inputs in `flake.lock`) and converted to WebKit's
content-blocker JSON at build time by `vwebbrowser-filtergen` (Brave's
`adblock` engine), into `share/vwebbrowser/filters/`. Nothing is fetched at
run time. Network rules and cosmetic rules (element hiding) are converted.
uBlock Origin's `!#include`s are expanded at build time
(`uassets-lists.sh`), and its `!#if` sections are evaluated as uBlock Origin
on a browser that is neither Chromium nor Firefox does (only `ext_ublock`
is true; `blocker.vlt` `preprocessed`). A cosmetic exception
(`site#@#selector`) whose generic rule is not in the same list is left out
of the conversion: Brave's converter would turn it into a hide on every
other site, and one such rule (a `:has()` from the unbreak list) stalled
YouTube's player. The uAssets lists convert to 8904 rules (uBlock filters),
76 (quick fixes), 1384 (unbreak) and 931 (privacy), far under WebKit's
150000-rule cap per list.

Scriptlets (`##+js(...)`) and procedural cosmetic rules (`#?#` with
`:has-text`, `:upward`, ...) cannot be content filters. For these, the
browser builds Brave's engine once at start (about 80 ms for the six
lists) from the raw lists and uBlock Origin's scriptlets. uBlock Origin is
pinned to a release tag and converted at build time by `scriptlets.mjs`. All
of these are installed in `share/vwebbrowser/filters/cosmetic/`. A site's
first page this session waits briefly while the browser asks the engine for
the site's scriptlets and procedural filters. The scriptlets then run in the
page's own world at document start, because they patch the page's globals.
The procedural filters run in the isolated world `vwebbrowser-cosmetic` at
document end. Both run only on that site's http(s) pages, top frame only,
and never on `vwb:` pages. uBlock Origin lets only its own lists call some
scriptlets (`trusted-*`, which rewrite responses and arguments). Here, only
the lists in `cosmetic/trusted/` may: the package puts uBlock Origin's uAssets
lists there and nothing else, so EasyList, EasyPrivacy or any list you add
cannot call them.

On the first start WebKit compiles each list into
`$XDG_CACHE_HOME/vwebbrowser/filters` (about 4 s for the six lists, compiled
side by side; measured on drakkar). Later starts
reuse the compiled lists, and a list that changed is compiled again. The log
says which happened. Until the lists are ready, no page loads, so no page
ever loads unblocked.

The shield button at the right of the toolbar switches blocking off (or back
on) for the selected tab's site, then reloads the tab. The switch is stored
per host in the state database (`site_settings.blocking`) and applies to
every tab on that host, scriptlets and procedural filters included. Pages
with no host (`about:`, `file:`) always block.

`VWEBBROWSER_FILTER_DIR` (environment only) replaces the lists with the
`*.json` files in another directory, and the engine's lists with its
`cosmetic/` subdirectory (`*.txt` and `scriptlets.json`; without one, only
the content filters apply). Set it to an empty value to turn
blocking off altogether. The package's wrapper sets it to the packaged lists
when it is unset.

### Keeping the lists fresh

YouTube changes its countermeasures every few weeks, and uBlock Origin's
lists follow within days, so a pin goes stale quickly. Every list is pinned
by a root flake input that `default.nix` reads from `flake.lock` (its commit
and NAR hash):

- `vwebbrowser-uassets`: uBlock Origin's lists, tracking uAssets' master;
- `vwebbrowser-easylist`: EasyList and EasyPrivacy, tracking the
  `gh-pages` branch of easylist/easylist, where the built lists are
  published (#708; about 2 MB as a tarball).

vbump (`.github/workflows/vbump.yml`, Mondays) opens one pull request per
input, so each gets its own: the new commit and NAR hash, every host
dry-built against it, merged by itself once CI is green and deployed by the
next switch. By hand: `nix flake update vwebbrowser-easylist` (or
`vwebbrowser-uassets`). Nothing is fetched at run time. The Flatpak manifest
mirrors both pins as tarballs and their sha256; they move at each release
(see [Flatpak](#flatpak)).

## Downloads

A link the page cannot show (an attachment, or a type WebKit does not
display) downloads into `download_dir`, under the name the server suggests.
A name that is taken gets a numeric suffix (`file (1).bin`). With
`download_ask = true`, a save dialog asks where instead, and closing it
cancels the download. A toolbar button shows the active downloads and their
progress.

Ctrl+J (or the button) opens `vwb:downloads`, newest first, with Cancel,
Retry, Open, Show in folder and Remove from list. Open and Show in folder use
the desktop's launcher (the XDG portal when there is one). Downloads are kept
in the state database (`downloads` table), so the list survives a restart. A
download that a closed browser left unfinished shows as failed.

## PDFs

A PDF opens in its tab. WebKitGTK 2.54 (nixpkgs' `webkitgtk_6_0`, 2.54.3
when this was written) has PDF.js built in: `application/pdf` counts as a
type it can show, so the download rule above lets it through, and WebKit
renders it with its own viewer page (`webkit-pdfjs-viewer://pdfjs/web/viewer.html`,
compiled into `libwebkitgtk-6.0`). The tab keeps the PDF's address. The
viewer runs in a document of its own, so the page reports no title, not even
the PDF's. vwebbrowser bundles no PDF viewer and fetches nothing for one. The
VM test reads the rendered page with OCR.

- Ctrl+S downloads the tab's address into `download_dir`, as any download
  goes (and is listed in `vwb:downloads`).
- Ctrl+Shift+E (Open externally) downloads it the same way. When it finishes,
  the file opens with the desktop's handler for its type (the XDG portal when
  there is one), as Open on `vwb:downloads` does.
- `pdf_inline = false` (or *Show PDFs in the tab* off in `vwb:settings`)
  downloads every PDF instead of showing it.

Both keys work on any web page, not only PDFs. Neither works on internal
pages, and neither works in private tabs, because the download would run
outside the private session.

## Session and history

The tab tree (its structure, order, addresses, titles and the selected tab)
is saved a second after it last changed, and once more as the browser
closes (`session_tabs`, rewritten whole in one transaction). The next start
restores it. Only the selected tab loads; the others load the first time
they are selected. An address given on the command line opens as an extra
top-level tab after the restored ones, selected. Ctrl+Shift+T reopens the
last closed tab (up to 25 are remembered for the run) at its old index under
its parent, or among the top-level tabs when the parent is gone. Folded
branches stay folded after a restart (`session_tabs.collapsed`).

Each tab also keeps its back/forward history and where each of its pages
was scrolled (#710): WebKit's own session state, saved with the tab
(`session_tabs.state`, opaque bytes, at most 256 KiB a tab; a tab over it
loads its address from scratch). It is captured when a page finishes
loading, just before a tab is unloaded, and for every tab as the last
window closes. After a restart, or when an unloaded tab is selected, the tab
comes back on the same page at the same position, and Back and Forward go
where they went before. If WebKit refuses saved bytes (its format can
change with a WebKit upgrade) the tab loads its address instead, and the log
says so. A private window's tabs keep theirs in memory only.

### Containers

A container is a separate cookie jar: its own WebKit network session, with
its own cookies, local storage, cache and HSTS. Define them in a settings
file:

```toml
[[containers]]
name = "Work"
colour = "#e5484d"

[[containers]]
name = "Shopping"
colour = "#30a46c"
```

or on `vwb:settings` as `Work=#e5484d, Shopping=#30a46c`. "Default" is
implicit. It keeps the directories the browser always used, so nothing
moves for existing users. Each other container lives under
`$XDG_DATA_HOME/vwebbrowser/containers/<key>` and
`$XDG_CACHE_HOME/vwebbrowser/containers/<key>`. The key is the name
lower-cased (`My Work` -> `my-work`), so a renamed container starts empty.
A later settings source replaces the whole list.

- **Opening:** the toolbar's container menu and the palette ("New tab in
  Work") open a new tab in a container. The palette's "Reopen in Work"
  opens the selected tab's address in a new tab there; its history stays
  behind. Ctrl+T opens in Default.
- **Children:** a page's `target=_blank` / `window.open`, Shift+F and view
  source open in the parent's container. WebKit shares a related view's
  session anyway.
- **The sidebar** shows each tab's container as a colour stripe, with its
  name as the tooltip. Default has none.
- **Restart:** the session (`session_tabs.container`, migration 0006)
  keeps each tab's container.
- **Per container:** cookies (`cookies.sqlite` in the container's data
  directory), clear on exit (every container's jar is cleared, each keeping
  the "keep me logged in" sites), "Clear site data" (the tab's container
  only) and accepted certificates (they belong to the session).
- **Shared:** per-site settings (`site_settings`: zoom, JavaScript,
  blocking, keep logged in, permissions), the HTTPS-only exceptions for the
  run, history, bookmarks and downloads (downloads restarted from
  `vwb:downloads` go through Default).

#### Proxies

Each container can have a proxy of its own (#508): every request of that
container's network session goes through it, and nothing else does.

```toml
[[containers]]
name = "Tunnel"
colour = "#30a46c"
proxy = "socks5://127.0.0.1:1080"
```

On `vwb:settings` the proxy follows the colour after a space:
`Tunnel=#30a46c socks5://127.0.0.1:1080, Work=#e5484d`.

- **Values:** `system` (the desktop's proxy settings, WebKit's default),
  `none` (always direct), or a proxy address
  `scheme://host:port` with the scheme one of `http`, `https`, `socks`,
  `socks4`, `socks4a` or `socks5` (http and https may leave the port
  out). Nothing may follow `host:port`, and credentials in the address are
  refused.
- **Unset:** a container without `proxy` uses the system's, as before 0.4.
  The Default container and private windows always use the system's; they
  never take a container's proxy.
- **Fails closed:** a proxy that is not one of the above makes the
  settings invalid: the browser does not start and names the container
  (from a file), or `vwb:settings` refuses to save it. A container never
  falls back to a direct connection because its proxy was wrong. A proxy
  that cannot be reached makes that container's loads fail.
- **DNS:** with `socks5` the proxy is given the host name and resolves it,
  so no name lookup for that container's pages leaves the machine outside
  the proxy.
- **Changes** on `vwb:settings` apply from the next request of the
  container's open tabs. A container taken out of the list keeps its
  proxy until its open tabs close.

### Windows and private windows

Ctrl+N opens another window with a tab tree of its own; Ctrl+Shift+N opens
a private window (its title ends in "(private)").

- **Keys and menus** act on the window you are in: Ctrl+T, Ctrl+Shift+T,
  Ctrl+1..9, the palette and the sidebar work on its tree.
- **Closing:** a window closes with its last tab. Its close button closes
  its tabs first, each page asked as Ctrl+W asks it (`beforeunload`). The
  last window's close button, or its last tab, ends the browser, and clear
  on exit runs then.
- **Moving a tab:** the palette's "Move tab to window N" or "Move tab to a
  new window" moves the selected tab with every tab under it, as they are
  (no reload), to the end of that window's top-level tabs. A window left
  without tabs closes. A tab never moves between a private and a normal
  window.
- **Session:** every normal window is saved and restored
  (`session_tabs.win`, migration 0007), each with its selected tab loaded.
- **Private windows** share one ephemeral WebKit session: cookies, local
  storage and the cache stay in memory and are gone when the last private
  window closes. Their pages are never recorded in history, their tabs are
  never saved or remembered for Ctrl+Shift+T, and their downloads are listed
  on `vwb:downloads` for the run only, never stored. Containers do not apply
  in a private window (it is a jar of its own). Bookmarks, per-site settings
  and permissions are shared, as in a normal window.

### Unloading idle tabs

A background tab that has not been selected for `unload_after_minutes`
(default 30, checked once a minute, so within a minute more) is unloaded:
its web view goes, and with it the web process and the page's memory. The
tab keeps its address, title, favicon and place in the tree, is dimmed in
the sidebar, and is saved with the session as before. Selecting it makes a
new view and brings the page back with its back/forward history and its
scroll position (see [Session and history](#session-and-history)). Never
unloaded: the selected tab, a pinned tab, a tab playing audio, one that is
loading, closing or asking for a permission, and one
whose page holds form input it has not sent (a field, box or choice changed
from what the page loaded with; a page that cannot be asked, e.g. between
loads, counts as holding some). Such a tab is asked again a period later.
Tabs restored but not yet selected are dimmed too, as they are not loaded
either. `0` switches unloading off; the setting applies at once (it is on
`vwb:settings`).

Every page load that commits is recorded (`visits`: address, title, host,
time); `vwb:` pages, `about:` and `data:` are not. Ctrl+H opens
`vwb:history`, newest first and grouped by day (UTC). Its search box
(`vwb:history?q=…`) lists the visits whose title or address contains the
text, ignoring ASCII case. Each entry can be opened or deleted. History is
kept until deleted, and clearing data on exit will not touch it.

### Muting tabs

A tab whose page plays audio shows a speaker in its sidebar row, before
the close button. Clicking the speaker, or Ctrl+M for the selected tab (also
in the command palette), mutes the tab; the row then shows the muted
speaker, even after the page goes quiet, and the same click or key unmutes
it. A muted tab stays muted across reloads and navigations, and when an
unloaded tab loads again. Muting is not saved: after a restart every tab
plays again.

### Pinned tabs

Right-click a tab's sidebar row and choose Pin tab, or press Ctrl+Shift+K
for the selected tab (also in the command palette): the tab becomes a
top-level tab after the window's other pinned tabs, ahead of every unpinned
one. Its child tabs stay its children. A pinned row shows a pin and no
close button; Ctrl+W and a middle-click on the row still close it, without
asking. Pinned tabs keep their place: a pinned tab dragged in the sidebar
moves only among the pinned tabs (dropping it onto another tab does
nothing), and any other tab dropped among them lands after them. A pinned
tab is never unloaded while idle. Unpin tab (or the key again) makes it the
first of the unpinned top-level tabs. Pinning is saved with the session
(`session_tabs.pinned`): after a restart the pinned tabs are pinned and
first again, and a pinned tab moved to another window stays pinned there.

## Bookmarks

The star at the end of the address bar shows whether the tab's page is
bookmarked. Ctrl+D (or the star) bookmarks it, at the top level with the
page's title, and opens a popover to change the title or the folder, or to
remove it. Only web pages and files can be bookmarked. Ctrl+Shift+O opens
`vwb:bookmarks`: the folder tree, a form for a new folder, and per bookmark
Open, Delete and a folder to move it to; deleting a folder moves what it held
up to its parent. Its search box (`vwb:bookmarks?q=…`) lists the bookmarks
whose title or address contains the text, each with its folder. Bookmarks and
folders live in the state database (`bookmarks`, `folders`).

## Import from Firefox and Chrome

`vwb:import` (type it in the address bar) lists the profiles it finds, each
with an Import button:

- Firefox and LibreWolf: every profile named in `~/.mozilla/firefox/profiles.ini`
  or `~/.librewolf/profiles.ini` that has a `places.sqlite`;
- Chromium and Chrome: every directory under `~/.config/chromium` or
  `~/.config/google-chrome` with a `Bookmarks` or `History` file.

Import adds the profile's bookmarks with their folders, under a top-level
folder named after the browser (then "Bookmarks Toolbar", "Bookmarks bar",
...), and its history. Firefox's tags, `place:` queries, bookmarklets and
separators are skipped, and so is any address that is not a web page or a
file. The database (`places.sqlite`, `History`) is copied into a private temp
directory first and read there, because the other browser locks it while it
runs; the profile itself is never written, and the copy is removed after.
Importing again adds only what is new: a bookmark whose address is already
bookmarked is skipped, an existing folder of the same name and parent is
reused, and a visit with the same address and time (to the millisecond) is
skipped. The page then shows what was added; the log says so too, without
addresses (`src/import.vlt`).

## Address-bar suggestions

Typing in the address bar opens a dropdown under it: up to 8 visited or
bookmarked pages whose address or title contains the text, then a search for
the text as the last entry. Pages whose address (without `https://` and
`www.`) or title starts with the text come first, then by frecency: each visit
counts by its age (within 4 days 100, 14 days 70, 31 days 50, 90 days 30,
older 10), and a bookmark adds 140. A page already open in another tab is
offered as "Switch to tab". The lookup waits until typing pauses for 80 ms,
and an answer for older text is never shown over newer text. The dropdown
never takes the keyboard focus: Up/Down move its selection, Enter or a click
opens a row, and Escape closes it.

## Command palette and link hints

Ctrl+Shift+P opens the command palette: one list of every shortcut's
action, the other open tabs, the bookmarks and the history. Typing filters
it fuzzily (the letters in order, anywhere in a row's name or address; word
starts and runs rank first). Up and Down pick a row, Enter or a click runs
it: an action as its shortcut would, a tab is switched to, a page loads in
the selected tab. Escape closes the palette.

Ctrl+Shift+A opens the same palette over the open tabs alone (every
window's, but a private window's tabs only in private windows): typing
filters them by title or address, Enter switches to the match and brings
its window up.

F shows link hints on the page: each visible link gets a label (home-row
letters). Typing a label follows its link; Shift+F opens it as a background
child tab instead. Escape cancels; BackSpace takes a letter back. F and
Shift+F go to the page first, so typing into a text field never starts
hints. While hints show, every key goes to the hints and none to the page.
The hint script is part of the browser (never fetched) and runs in its own
script world, out of the page's scripts' reach.

## Internal pages

The browser's own pages use the `vwb:` scheme (`vwb:downloads`,
`vwb:history`, `vwb:bookmarks`, `vwb:source?tab=N`, `vwb:settings`,
`vwb:scripts`, `vwb:import`, `vwb:shortcuts`, `vwb:clear`). Their links and forms to actions use
`vwb-action:<page>/<verb>?<args>` (`src/pages.vlt`). A web page cannot open,
frame or read a `vwb:` page, and cannot follow a `vwb-action:` link: every
navigation passes a gate in WebKit's `decide-policy`, and the scheme is
registered as local, display-isolated and no-access. Internal pages run no
script (their CSP forbids it), and everything they show from the web (file
names, URLs) is escaped.


## Dark mode

Pages see `prefers-color-scheme: dark` when GTK's interface color scheme
is dark. WebKitGTK 2.54, built for GTK 4.20 and later, reads it from GTK
itself and reads nothing else: only the GtkSettings
`gtk-interface-color-scheme` (`SystemSettingsManagerProxyGtk.cpp`). On
Wayland, GTK fills it from the Settings portal's `color-scheme`, which is
GNOME's `color-scheme = prefer-dark`, and pages follow a change live.
Elsewhere (X11, no portal) set `gtk-interface-color-scheme=dark` in
`~/.config/gtk-4.0/settings.ini`. A dark theme name, `GTK_THEME=…:dark`
and `gtk-application-prefer-dark-theme` do not count any more, and the
browser uses no libadwaita, so it sets nothing itself. The browser's own
`vwb:` pages follow the same query.

"Force dark mode" in the [site panel](#site-panel), off by default, is per
site (`site_settings.force_dark`): a bundled user style sheet
(`src/darkmode.css`, never fetched) inverts the page and turns its hues
back, and inverts images, video, canvases and frames again so they show as
they are. It goes to the edge through the injection path of [user
scripts and styles](#user-scripts-and-styles), as the group `darkmode`,
allowed on the forced sites' http and https pages only (`vwb:` pages are
never touched). `src/darkmode.vlt` decides.

## Spell checking

On by default (`spell_check`): WebKit's spell checker underlines misspelled
words in text fields and text areas, in the `spell_languages` (default
`["en_US"]`). Both are live on
`vwb:settings` (the languages as a comma-separated list) and go to the
shared web context with `Configure`.

WebKit checks through enchant, whose hunspell provider reads
`<dir>/hunspell/<language>.{aff,dic}` for every `$XDG_DATA_DIRS` entry, and
`~/.config/enchant/hunspell`. The package wrapper appends its dictionaries to
`XDG_DATA_DIRS`: `hunspellDicts.en_US` by default, others with
`vwebbrowser.override { spellDictionaries = [hunspellDicts.de_DE ...]; }` (or
a dictionary dropped into `~/.config/enchant/hunspell`). Nothing is fetched
at run time. A listed language with no dictionary is skipped. An empty list
is an error; set `spell_check = false` instead.

## User scripts and styles

Greasemonkey-style scripts and per-site CSS, from
`$XDG_CONFIG_HOME/vwebbrowser` (default `~/.config/vwebbrowser`;
`src/userscripts.vlt`):

- `scripts/*.user.js` with a `// ==UserScript==` block: `@name`, `@match`
  (Chrome match patterns; `@include` too when it is one), `@exclude` /
  `@exclude-match`, `@run-at` (`document-start`, else the document's end),
  `@noframes`. No `@match`: every web page. Scripts run in the page's own
  JavaScript world, as Greasemonkey's `@grant none`; the `GM_*` APIs are not
  provided.
- `styles/<host>.css` applies to that host and the hosts under it;
  `styles/*.user.css` by its own `==UserStyle==` block (the same keys), or on
  every web page without one. Styles beat the page's own rules (user level).

Only http, https and file pages can be matched, so nothing runs on `vwb:`
pages. A file whose `@exclude` cannot be honoured (a glob that is not a match
pattern), whose every `@match` is unusable, or that has no metadata block is
not run. `vwb:scripts` lists every file with where it runs and what is wrong
with it, and switches each one off or on (kept in the state database). The
files are checked every 2 seconds; a change applies from each page's next
load, with no restart.

## HTTPS-only

On by default (`https_only`). A plain `http://` page load is never made:
the browser loads the `https://` address instead. That covers typed and
restored addresses, links, forms, back and forward, and redirects
(`decide-policy`), plus a script's main-frame navigation, which is stopped
as it starts. Localhost, `*.localhost` and IP addresses are left alone.
When the https load fails, the tab shows "HTTPS-ONLY: <host>" with Retry and
"Continue to http (this session)". Continue lets that host load over http
until the browser exits. It is never stored, and the site panel and its
button say "Not secure" for it. The same goes for a site whose certificate
was accepted with Proceed. `src/privacy.vlt` decides, and
`src/gtk_edge/internal.rs` upgrades.

## Clear on exit

On by default (`clear_on_exit`). When the window closes, or its last tab
does, WebKit's cookies, local storage, IndexedDB, caches and HSTS records go
for every site except those marked "Keep me logged in" in the site panel.
A record stays when a kept host is under its domain. History, bookmarks,
site settings and the session are the browser's own SQLite store, so they
stay. Exit waits at most 5 s for WebKit (an id_effect timeout). Past that,
or if the clear fails, the log says so and the browser exits normally. If
the store cannot list the kept sites, nothing is cleared (logged).

## Clear browsing data

Ctrl+Shift+Delete (also in the command palette, and linked from
`vwb:history` and `vwb:settings`) opens `vwb:clear`: a time range (the last
hour, today since local midnight, the last 7 days, or everything) and what
to clear:

- **Browsing history**: the visits from then on (`visits`).
- **Cookies and site data**: WebKit's local storage, IndexedDB, service
  workers, HSTS records and the rest, changed from then on, and every
  cookie whatever the range (WebKitGTK cannot delete cookies by age: its
  soup backend logs "not supported yet" and deletes none).
- **Cached images and files**: WebKit's memory and disk caches.
- **The downloads list**: the rows of downloads started from then on that
  are not still running. The downloaded files stay where they are.
- **Remembered site permissions**: the allow and deny answers of the sites
  whose settings changed from then on. Their other settings (zoom,
  JavaScript, blocking) stay.

Cookies, site data and the cache are cleared in every network session at
once: the Default container, each container's, and the private windows'
when one is open. Bookmarks, settings, the saved session (pinned tabs
included) and the open tabs are never touched, and the open tabs keep
working. The page then says what was cleared (or, if WebKit could not
finish, that not everything was, with the reason in the log). The browser
keeps no passwords, so there are none to clear.

## Error pages and sign-in

A page that does not load shows why (the site did not answer, no such file,
an address the browser cannot open, a blocked port) under its own address,
with a Retry link. A site whose certificate is not accepted shows what is
wrong with it (each problem, who it is for, who issued it, when it is valid),
with Retry and "Proceed anyway (this session)": that accepts the certificate
for that host only, in memory, until the browser exits; it is never stored.
These pages are generated by the browser (`src/errorpages.vlt`), and only
their own Retry and Proceed links pass the internal-pages gate: a web page
can never follow them, and Proceed works only while the tab's last load
failed on its certificate. A load that WebKit reports as cancelled when no
one cancelled it (no Stop, no newer load, no download) shows "Loading
<host> was interrupted" and is tried once more by itself, 1.5 s later, as a
reload of that page; if it is cut off again, the page stays. Never more
than one automatic retry per load, and Stop cancels it. Retry on any of
these pages is a reload of the failed address too, not a new load of it
(#706).

A site asking for HTTP basic or digest sign-in gets a dialog; a refused
answer asks again. What is typed goes to that one request and nowhere else:
nothing is saved or logged. No network session (Default, a container, a
private window) has WebKit's persistent credential store on, so a password
cannot reach the desktop's keyring either (#556).

## Security keys (WebAuthn)

A site can ask for a USB security key (FIDO2, or an older U2F key) to
register it or to sign in with it: `navigator.credentials.create()` and
`.get()` with `publicKey` options (#819). WebKitGTK has no WebAuthn of its
own (WebKit bug 205350), so vwebbrowser is the WebAuthn client:

- A dialog names the site and says what the key waits for: a touch, its
  PIN (with the tries left after a wrong one), which key when several are
  plugged in, which account when the key holds several for the site.
  Cancel, Escape or closing it ends the request. Loading another page in the
  tab, or closing the tab, ends it too. One request runs at a time.
- The key is spoken to by Mozilla's `authenticator` library (the one Firefox
  uses), over USB only.
- **What binds a signature to a site is the browser's, never the page's.**
  The origin is the address the page was loaded from, as the browser knows
  it. The RP ID must be that host or a registrable suffix of it (the Public
  Suffix List, compiled in), and an AppID must be on the same site. The one
  exception is the one Chromium and Firefox make: Google's two
  `www.gstatic.com/securitykey/…/origins.json` AppIDs, for pages on
  google.com, which older keys registered with Google sign in with. The
  client data is built and hashed by the browser. Pages must be https, or
  on `localhost`.
- **Only the page's own top frame can ask, and the page cannot reach the
  browser directly.** WebKitGTK does not say which frame, or what origin, a
  script message comes from. So the browser's message handler lives in a
  script world of its own that no page script and no frame can see. The one
  script there runs in the top frame only and tells the browser what origin
  its document has; the page's side can only hand it a request. A request
  is taken only from the page the tab loaded last, and only from the tab in
  front. A frame, a page the tab has left, a sandboxed document and a tab
  in the background get `NotAllowedError` and no dialog.
- **Never on a site whose certificate error you bypassed.** After "Proceed
  anyway" whoever answers may not be the site, so it gets no security key.
- **Nothing is stored.** No table, no file, in any window or container. The
  PIN goes from the dialog to the key library: it is never logged or
  written, and the browser's own copy is wiped once it is handed over.
  Credentials live on the key.
- The site is asked nothing about your key's make and model unless it
  requests an attestation; then the dialog says so.

On NixOS the user at the seat can use a plugged-in key with no setup:
systemd's own udev rules mark FIDO devices and give them to the logged-in
user. In the Flatpak it needs `--device=all` (below).

What is not done is under Known gaps.

## Flatpak

Outside NixOS, vwebbrowser installs as the Flatpak
`io.github.Industrial.vwebbrowser`, built from `flatpak/`:

- `io.github.Industrial.vwebbrowser.yml`: the manifest. Runtime
  `org.gnome.Platform` 51, which ships WebKitGTK 6.0 2.54, GTK 4.24, libsoup 3,
  GStreamer (with libav) and enchant with the hunspell dictionaries for
  spell checking. Rust comes from the SDK extension
  `org.freedesktop.Sdk.Extension.rust-stable` (26.08, rustc 1.98), and node from
  `node24`, for `scriptlets.mjs` at build time only.
- `cargo-sources.json`: every crate in `Cargo.lock` as a crates.io archive with
  its sha256, written by
  [flatpak-cargo-generator](https://github.com/flatpak/flatpak-builder-tools/tree/master/cargo).
- The desktop file, the AppStream metainfo (GPL-3.0-or-later) and the icon,
  all named after the app id.

Every source is pinned and checksummed: the crates, EasyList and EasyPrivacy
at `flake.lock`'s `vwebbrowser-easylist` rev and uBlock Origin's uAssets at
its `vwebbrowser-uassets` rev (each tarball's sha256), and uBlock
Origin's release
tarball at `default.nix`'s tag. flatpak-builder builds without network, the
lists are converted at build time exactly as `default.nix` does, and nothing
is fetched at run time.

```sh
flatpak --user remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak-builder --user --install-deps-from=flathub --force-clean --install \
  build-dir rust/tools/vwebbrowser/flatpak/io.github.Industrial.vwebbrowser.yml
flatpak run io.github.Industrial.vwebbrowser https://example.org
```

When `Cargo.lock` changes, regenerate the crate sources:
`python3 flatpak-cargo-generator.py Cargo.lock -o flatpak/cargo-sources.json`.
When the uBlock Origin tag changes in `default.nix`, or at a release after
vbump moved `vwebbrowser-easylist` or `vwebbrowser-uassets`, change the
same URL and sha256 in the manifest.

### Sandbox permissions

The manifest's `finish-args` grant this much and no more:

| Permission | Why |
|---|---|
| `--share=network` | web pages |
| `--socket=wayland`, `--socket=fallback-x11`, `--share=ipc` | the window: Wayland, or X11 where there is no Wayland |
| `--device=dri` | GPU rendering (`VWEBBROWSER_HARDWARE_ACCELERATION`) |
| `--socket=pulseaudio` | audio and video sound |
| `--device=all` | USB security keys (WebAuthn): a key is a `hidraw` device, and Flatpak has no narrower permission for one. It opens every device node the user can already open to the app |
| `--filesystem=xdg-download` | `download_dir`, the XDG download folder |

There is no access to the rest of home. The save dialog (`download_ask = true`)
and Open / Show in folder in `vwb:downloads` go through the desktop portals
(FileChooser, OpenURI), which GTK uses on its own inside a Flatpak. A file
saved outside the download folder is written through the portal. WebKit's web
processes run in WebKit's own nested sandbox (the Flatpak portal). Settings,
state and caches live under `~/.var/app/io.github.Industrial.vwebbrowser/`,
not in `~/.config/vwebbrowser`.

CI (`.github/workflows/flatpak.yml`) builds the Flatpak on the release tags
(`vwebbrowser-v*`) only, runs Flathub's `flatpak-builder-lint` on the manifest
and on the build, and keeps the bundle as an artifact.

### Submitting to Flathub

The submission is made by the owner, from the owner's account, as a pull
request to `flathub/flathub` (https://docs.flathub.org/docs/for-app-authors/submission):

1. Fork https://github.com/flathub/flathub on GitHub, with "Copy the master
   branch only" switched off, so that the fork has the `new-pr` branch.
2. `git clone --branch=new-pr git@github.com:<owner>/flathub.git && cd flathub`,
   then `git checkout -b io.github.Industrial.vwebbrowser`.
3. Copy `flatpak/io.github.Industrial.vwebbrowser.yml` and
   `flatpak/cargo-sources.json` into the root of that clone, and leave
   everything else in it unchanged.
4. In the copied manifest, replace the `type: dir` source (its `path`,
   `dest` and `skip`) with the release tag of the repository. Nothing else
   changes: the module's `subdir` already points at the crate inside it.
   ```yaml
   - type: git
     url: https://github.com/Industrial/nixos-dotfiles.git
     tag: vwebbrowser-v0.5.1
     commit: <the tag's commit, `git rev-list -n1 vwebbrowser-v0.5.1`>
   ```
5. Optionally, a `flathub.json` with `{"only-arches": ["x86_64"]}`, for
   x86_64 only (the build is tested there and nowhere else).
6. Check it the way Flathub does:
   `flatpak run --command=flathub-build org.flatpak.Builder --install io.github.Industrial.vwebbrowser.yml`,
   then `flatpak run --command=flatpak-builder-lint org.flatpak.Builder manifest io.github.Industrial.vwebbrowser.yml`
   and `… repo repo`.
7. Commit, push the branch to the fork, and open a pull request against
   **`new-pr`** (not `master`) titled "Add io.github.Industrial.vwebbrowser".
8. The reviewers' build bot runs on `bot, build`. Once the pull request is
   merged, Flathub creates `flathub/io.github.Industrial.vwebbrowser`, and
   later releases are pull requests there. To get the verified badge, log in at
   https://flathub.org/developers as the `Industrial` GitHub account and verify
   the app id `io.github.Industrial.vwebbrowser`.

## Tests

- `cargo test`: the Voltaic `test` blocks (pure core, and the services against
  a fake UI; no display).
- `nix build .#checks.x86_64-linux.vwebbrowser-vm -L` (`vm-test.nix`): X11 in a
  VM against fixtures served over HTTPS by a test CA (JavaScript, CSS layout, a
  web font, VP9 and H.264 video, `target=_blank` child tabs, exit 0 on close,
  a tracker request blocked by default and allowed once the shield switches
  blocking off for the site, across a restart, a download landing byte for
  byte in `~/Downloads` and listed by Ctrl+J, a web page refused `vwb:` and
  `vwb-action:`, the ask mode's save dialog cancelling when closed, and a
  three-level tab tree restored after a restart with only the selected tab
  loaded, Ctrl+Shift+T putting a closed tab back in place, and history
  search by title and by address, Ctrl+D listed on `vwb:bookmarks` and
  found by its search, Ctrl+U opening the page's source, the failure page
  and its Retry, the TLS page and its Proceed (gone after a restart), and the
  sign-in dialog asking again after a wrong password, a remembered
  permission, JavaScript switched off for a site in the site panel (also
  after a restart) and on again, and Clear site data emptying a page's
  cookie and storage, a `beforeunload` page kept open when its close is
  cancelled, a hung one closed within 10 seconds with exit 0, and an idle
  background tab unloaded after a minute, one web process fewer, then loaded
  again when selected, and `wp foo` in the address bar going to the test
  engine from `/etc/xdg`).
  A YouTube watch page served offline as `www.youtube.com` must come out with
  no ad placements (`tests/fixtures/site/youtube.html`, `YT-FIXTURE-CLEAN`).
  CI does not run VM tests on pull requests, so run this by hand before
  merging a change it covers; the nightly run (below) catches what slips.
- `tests/live/youtube-ads.sh STORE_PATH LABEL` (#565): the built package
  against the real youtube.com, in a private Xvfb, D-Bus session and temp
  profile per video. A test-only user script writes the verdict into the
  title (`YT-AD-SHOWING`, `YT-ADPLACEMENTS-<n>`, `YT-CLEAN`). It needs the
  network, so it is run by hand, not in CI.
- `nix build .#checks.x86_64-linux.vwebbrowser-egress-vm -L`
  (`egress-vm-test.nix`): the browser's own network traffic, counted and
  dropped by nftables in the VM.
- `nix build .#checks.x86_64-linux.vwebbrowser-webauthn-vm -L`
  (`webauthn-vm-test.nix`, #819): security keys with no real key. QEMU's
  emulated FIDO2 key (CanoKey) and U2F key are plugged in and out through
  its monitor, and a relying party on the test server
  (`tests/fixtures/webauthn/rp.py`, python-fido2) verifies every answer on
  its side. Registration and sign-in; no key until the timeout; Escape; an
  excluded key; a PIN with a wrong try first; a frame from another origin
  that tries every way in; the U2F key; the PIN in no file. nixpkgs
  builds QEMU without those keys, so this check builds QEMU itself.
- `nix build .#checks.x86_64-linux.vwebbrowser-live-switch -L`
  (`features/network/vwebbrowser/test-live-switch.nix`): drakkar's own
  configuration, booted without the default and with a LibreWolf pin in the
  user's `mimeapps.list`, switched live into the default and out again.
  After each step, as the user: `xdg-mime query default`, `gio mime`, and
  `xdg-open` starting the right browser.
- Nightly (#709, `.github/workflows/vwebbrowser-nightly.yml`): the VM checks
  above against main on a GitHub-hosted runner with KVM, at 02:37 UTC:
  `vwebbrowser-vm`, `vwebbrowser-egress-vm` and `vwebbrowser-webauthn-vm`
  every night, and
  `vwebbrowser-live-switch` only on Sundays, because it builds drakkar's
  whole system first (about 2450 derivations on the runner). By hand:
  `gh workflow run vwebbrowser-nightly.yml --ref main`, and add
  `-f live-switch=true` for all three. A failure opens the issue "vwebbrowser
  nightly failing" (or comments on it) with the run link and the last
  subtest each failing check reached. A green run closes it, except a night
  without live-switch when live-switch is what failed
  (`bin/ci/vwebbrowser-nightly-issue`). No fleet host is involved.

## Known gaps (0.5.1)

- **Security keys: USB only.** No built-in authenticator and no synced
  passkeys (a site's "use a passkey from this device" finds none), no
  sign-in with a phone (QR), no Bluetooth or NFC keys, no autofill of
  passkeys in sign-in forms (conditional mediation), and no WebAuthn inside
  frames: only a page's top frame can ask. There is no page to manage a key
  (set or change its PIN, list or delete its credentials): use the key
  maker's tool.

- **No WebRTC.** Video and voice calls (Meet, Jitsi, Teams) do not work:
  nixpkgs builds WebKitGTK without its experimental features, WebRTC among
  them, and turning it on means building WebKitGTK ourselves. It was left
  out of 0.5.0 (gap list #628).
- **Clear browsing data's ranges.** Cookies are cleared for all time
  whatever the range (WebKitGTK 2.54 cannot delete cookies by age). The
  range for remembered permissions goes by when the site's settings last
  changed, not by when each answer was given. The list of recently closed
  tabs (Ctrl+Shift+T) is kept.
- **Exceptions across lists.** WebKit applies a list's exceptions to that
  list only, so uBlock Origin's unbreak list cannot lift an EasyList rule,
  and its exceptions without a rule of their own are dropped (above).
- **The live YouTube check.** From drakkar's network, YouTube serves a
  signed-out profile no ads at all, even with blocking off, so the live
  check proves the lists' YouTube rules run in the real page (an ad-laden
  player response assigned the way YouTube ships it comes out pruned), not
  that a pre-roll was skipped. A signed-in profile was not tested.
- **Proxies.** No proxy credentials, no per-container list of hosts that
  skip the proxy, and the Default container and private windows only ever
  use the system's proxy. The VM test covers SOCKS5 and HTTP (with an HTTP
  proxy that is down, the container's load fails rather than going
  direct); HTTPS proxies and SOCKS4 are not tested in a VM.
- **The iframe JavaScript edge.** WebKitGTK's `decide-policy` cannot tell a
  frame's navigation from the page's. A link clicked inside an iframe to a
  site with JavaScript off turns the page's JavaScript off until the next
  main-frame load.
- **The frame http upgrade.** For the same reason, a plain http link or form
  inside a frame is upgraded as a page load, and the whole tab goes there.
- **Window-close `beforeunload`.** Closing the window does not run
  `beforeunload` handlers; only closing a tab does.
- **The TLS first-load retry.** WebKit preconnects to a site as it loads
  it. When the main load takes over that half-open connection and the
  preconnect refuses the certificate, the load fails as "cancelled", not
  as a TLS error (WebKitGTK 2.54 + libsoup 3; nothing in the API turns the
  preconnect off). The browser retries once by reloading the interrupted
  page, which WebKit does not preconnect (#532, #541). A load cut off
  twice shows "Loading <host> was interrupted" rather than the TLS page.
- **Not on Flathub yet.** The Flatpak builds and runs, but it has not been
  submitted (that is the owner's step, from the owner's account). Flathub's
  linter requires `github.com/Industrial/vwebbrowser` to exist for this app
  id, and the code lives in this repository. Before submitting, the owner
  creates that repository or asks Flathub for the `appid-url-not-reachable`
  exception (`flatpak/lint-exceptions.json`).
- **The Flatpak was run on drakkar only.** It was run in a private Xvfb, with
  a page and a download, but not yet on a non-NixOS host. The save dialog
  and Open / Show in folder use the portals, which that run did not click
  through.
- **Flatpak spell checking** uses the GNOME runtime's dictionaries, not the
  Nix package's `spellDictionaries`.

## Licence

vwebbrowser is licensed under the GNU General Public License, version 3 or
(at your option) any later version (GPL-3.0-or-later; see `LICENSE`). Only
this crate is relicensed; the rest of the repository keeps its own licence.
The package bundles uBlock Origin's scriptlet resources and its uAssets filter
lists (both GPL-3.0), which Nix
fetches at build time from a pinned release and commit (`default.nix`,
`flake.lock`). It also bundles
Mozilla's Readability.js (Apache-2.0, vendored in `src/readability/` with its
`LICENSE.md`) for the reader view. The PDF viewer is WebKitGTK's own
(PDF.js, Apache-2.0, part of the `webkitgtk_6_0` runtime dependency), so
the package bundles no copy of it. Apache-2.0 code may be combined with
GPL-3.0 code, and the combined work is distributed under GPL-3.0-or-later.
Nothing is fetched at run time.
