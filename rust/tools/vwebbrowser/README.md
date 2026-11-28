# vwebbrowser

A minimal WebKitGTK 6.0 browser with a tree of tabs. The program is an
id_effect value written in Voltaic (`src/*.vlt`). The only Rust is the GTK edge
(`src/gtk_edge.rs`, `src/gtk_edge/`, `src/main.rs`). Plain GTK4, no libadwaita.

It is installed alongside librewolf by `features/network/vwebbrowser` (drakkar
only) and is not the default browser.

## Usage

```
vwebbrowser [URL]
```

With no URL it opens the homepage. The address bar takes a URL (`https`,
`http`, `file` and `about` are allowed; a bare host such as `example.org` or
`localhost:8080` gets `https://`) or a search.

Links that open a new window (`target=_blank`, `window.open`) open a **child
tab** of the page that opened them, in the background. The sidebar shows the
tree. Closing a tab promotes its children in its place. Closing the last tab,
or the window, exits 0. A usage error exits 2, and a failure exits 1.

## Shortcuts

| Keys | Action |
|---|---|
| Ctrl+T | New tab |
| Ctrl+W | Close tab (the last one quits) |
| Ctrl+L | Focus the address bar |
| F5, Ctrl+R | Reload |
| Alt+Left / Alt+Right | Back / Forward |
| Ctrl+Tab / Ctrl+Shift+Tab | Next / previous tab, depth-first through the tree |
| Escape (address bar) | Restore the page's address |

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

`search_template` must contain `{query}`. A malformed file is an error that
names the file. On a host with `features.network.searx` enabled, the feature
module writes `/etc/xdg/vwebbrowser/config.toml` with the local SearXNG
(`http://localhost:4001/search?q={query}`). Otherwise the default is DuckDuckGo.

Set `hardware_acceleration = "never"` on a display without GL. With `always`,
pages render blank there.

The log is JSON lines in `$XDG_STATE_HOME/vwebbrowser/log` (default
`~/.local/state`). URLs are reduced
to their origin at info level.

State (site settings now; history, sessions and bookmarks later) is a SQLite
database at `$XDG_DATA_HOME/vwebbrowser/state.db` (default `~/.local/share`),
migrated on start from `migrations/`. If it cannot be opened, the browser
warns in the log and keeps state in memory for that run.

## Tests

- `cargo test`: the Voltaic `test` blocks (pure core, and the services against
  a fake UI; no display).
- `nix build .#checks.x86_64-linux.vwebbrowser-vm -L` (`vm-test.nix`): X11 in a
  VM against fixtures served over HTTPS by a test CA (JavaScript, CSS layout, a
  web font, VP9 and H.264 video, `target=_blank` child tabs, exit 0 on close).
  CI does not run VM tests on pull requests, so run this by hand.

## Known gaps (for 0.2)

- Back and Forward are always enabled, even with no history.
- `beforeunload` handlers do not run when a tab is closed.
- No ad or tracker blocking yet.
- Single instance and `--new-tab` wait on a local transport for id_effect RPC.
