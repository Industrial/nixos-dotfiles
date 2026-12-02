//! The GTK edge: the only Rust in vwebbrowser that names a widget.
//!
//! The seam (`.maestro/specs/vwebbrowser.md`): id_effect owns the program;
//! GTK owns one thread. The root fiber (`app::program`) runs on
//! `id_effect_tokio`; the main thread runs `gtk::Application::run` and
//! nothing else.
//!
//! - Effects -> GTK: [`GtkUi`] is the live `UiPort`. `send(cmd)` is an
//!   effect that hands the plain-data command to the main context with
//!   `MainContext::invoke`; [`apply`] runs it on the GTK thread against the
//!   thread-local [`Registry`], where the web views live keyed by `TabId`.
//! - GTK -> effects: signal handlers offer a `UiEvent` to the `UiEvents`
//!   queue with `try_offer`, a synchronous node that `Runtime::try_block_on`
//!   settles inline (the GTK thread is outside any tokio context, so the
//!   call is allowed, and it never parks).
//!
//! Signal handlers never borrow the registry: a WebKit or GTK call made
//! while a command is applied can emit a signal synchronously. What they
//! need (the outbox, the selected tab, the widgets, the views made for
//! `create`) is in [`Shared`], whose cells are only borrowed briefly.
//!
//! The window: a horizontal `Paned`, the tab tree on the left
//! ([`sidebar`]), and on the right a toolbar (Back, Forward, Reload/Stop,
//! the address bar with the load progress) over a `Stack` of web views
//! ([`view`]), one per tab. Plain GTK4.
//!
//! No widget ever crosses: the `.vlt` modules see `Ui`, `UiEvents`, `TabId`,
//! `UiCmd` and `UiEvent` only.

mod bookmarks;
mod containers;
mod cosmetic;
mod downloads;
mod failures;
mod hints;
mod historymenu;
mod injection;
mod internal;
mod linkmenu;
mod pagetools;
mod palette;
mod permissions;
mod reader;
mod sidebar;
mod sitepanel;
mod suggest;
mod view;

use std::cell::{Cell, OnceCell, RefCell};
use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::process::ExitCode;
use std::rc::Rc;
use std::sync::Arc;

use gtk::gio::ApplicationHoldGuard;
use gtk::glib;
use gtk4 as gtk;
use id_effect::{Effect, Exit, sync};
use id_effect_process::{NodeName, ProcessNode};
use id_effect_tokio::TokioRuntime;
use webkit6::prelude::*;
use webkit6::{NetworkProxyMode, NetworkProxySettings, NetworkSession, URISchemeRequest, WebView};

use crate::app;
use crate::error::UiError;
use crate::keymap::{self, Action, Chord, Phase};
use crate::ui::{
    self, Container, Proxy, TabId, Ui, UiCmd, UiEvent, UiEvents, UiPort, ViewConfig, WindowId,
    ZoomStep,
};

/// The application id (GApplication, the desktop entry, the Wayland app id,
/// and the D-Bus name the first instance owns: single instance, #502).
pub const APP_ID: &str = "io.github.Industrial.vwebbrowser";

const WINDOW_TITLE: &str = "vwebbrowser";

/// The shield's icon and tooltip, blocking on and off.
const SHIELD_ON: (&str, &str) = (
    "security-high-symbolic",
    "Blocking ads and trackers on this site (click to allow them)",
);
const SHIELD_OFF: (&str, &str) = (
    "security-low-symbolic",
    "Ads and trackers are allowed on this site (click to block them)",
);

/// The live window as a `UiPort`: every command goes to the GTK thread.
#[derive(Debug, Clone, Copy, Default)]
pub struct GtkUi;

impl UiPort for GtkUi {
    fn send(&self, cmd: UiCmd) -> Effect<(), UiError> {
        sync(move || glib::MainContext::default().invoke(move || apply(cmd)))
    }
}

/// How signal handlers reach the effect world: the queue, and a runtime to
/// settle the (synchronous) offer with.
#[derive(Clone)]
struct Outbox {
    events: UiEvents,
    runtime: TokioRuntime,
}

impl Outbox {
    fn emit(&self, event: UiEvent) {
        match self
            .runtime
            .runtime()
            .try_block_on(ui::offer(&self.events, event))
        {
            Ok(Exit::Success(_)) => {}
            Ok(Exit::Failure(cause)) => {
                eprintln!("vwebbrowser: dropping a window event: {cause:?}")
            }
            Err(e) => eprintln!("vwebbrowser: dropping a window event: {e}"),
        }
    }
}

/// The window's widgets, built once on `activate`.
struct Widgets {
    window: gtk::ApplicationWindow,
    stack: gtk::Stack,
    entry: gtk::Entry,
    /// Back and Forward: on only while the selected tab has history.
    back: gtk::Button,
    forward: gtk::Button,
    /// Their history menus (right-click, long-press, Shift+Alt+Left/Right).
    history: historymenu::Menus,
    reload: gtk::Button,
    shield: gtk::ToggleButton,
    /// The bookmark star and its popover.
    star: gtk::Button,
    star_popover: gtk::Popover,
    /// The reader button: shown while the selected tab's page is readerable.
    reader: gtk::Button,
    /// The address bar's suggestions.
    dropdown: suggest::Dropdown,
    /// The downloads indicator (hidden while none is active) and its text.
    downloads: gtk::Button,
    downloads_label: gtk::Label,
    selection: gtk::SingleSelection,
    /// The find bar, and what fullscreen hides.
    tools: pagetools::PageTools,
    /// "New tab in" a container (hidden while none is configured).
    containers: containers::Menu,
    /// The inline permission bar.
    permission_bar: permissions::Bar,
    /// The site-info button and its panel.
    site: sitepanel::Panel,
    /// The command palette (Ctrl+Shift+P).
    palette: palette::Palette,
    /// The window-wide shortcut controllers (SetKeymap rebinds them).
    keys: Keys,
}

/// What every window's signal handlers share (main thread only).
struct Common {
    outbox: Outbox,
    /// The program's `Configure`: every view's own settings start from it.
    config: RefCell<Option<ViewConfig>>,
    /// Set once F12 turned developer extras on (for every view).
    inspecting: Cell<bool>,
    /// The sites where JavaScript is off (`ScriptsOff`).
    scripts_off: RefCell<HashSet<String>>,
    nonce: Cell<u64>,
    /// Views made for `create`, waiting for their `AdoptChild`.
    stash: RefCell<HashMap<u64, (WebView, view::Tag)>>,
    /// Content filters (ad and tracker blocking), per tab.
    blocking: RefCell<view::Blocking>,
    /// Injected scripts and style sheets, per group (`SetUserContent`).
    injection: RefCell<injection::Injection>,
    /// Navigations held for a host's scriptlets and procedural filters.
    cosmetic: RefCell<cosmetic::Held<webkit6::PolicyDecision>>,
    /// Every wired view's tag (its tab and its internal-pages gate), for
    /// the handlers that only have the view (the scheme handler, `load`).
    tags: RefCell<HashMap<WebView, view::Tag>>,
    /// Tabs whose view may share its web process with another's: an opener
    /// of a `create`d view, and the adopted child (an unload must not end
    /// that process).
    related: RefCell<HashSet<TabId>>,
    /// Internal-page requests waiting for the program's HTML.
    requests: RefCell<HashMap<u64, URISchemeRequest>>,
    /// The downloads in progress.
    downloads: downloads::Downloads,
    /// Which tabs show a bookmarked page (the star).
    stars: bookmarks::Stars,
    /// Which tabs show a readerable page (the reader button).
    readers: reader::Readers,
    /// What SetHistory last said per tab: (can go back, can go forward).
    history: RefCell<HashMap<TabId, (bool, bool)>>,
    /// Sign-in requests waiting for the user (and their dialogs).
    auths: RefCell<failures::Auths>,
    /// Permission requests waiting for the program, and the bar's asks.
    permissions: permissions::Pending,
    /// HTTPS-only: the hosts `AllowHttp` let load over plain http (this
    /// session only).
    http_allowed: RefCell<HashSet<String>>,
    /// The hosts whose certificate was accepted with Proceed (this session
    /// only): the site button shows them as not secure.
    overridden: RefCell<HashSet<String>>,
    /// The configured containers (SetContainers; Default is not listed).
    containers: RefCell<Vec<Container>>,
    /// The last SetKeymap's table, for windows made after it.
    keymap: RefCell<Option<Vec<keymap::Binding>>>,
    /// Every open window, and the window each tab is in.
    windows: RefCell<HashMap<WindowId, Rc<Shared>>>,
    placement: RefCell<HashMap<TabId, WindowId>>,
}

/// One window's: its widgets and what its signal handlers read and update
/// (main thread only); what every window shares is the `Common` it derefs
/// to.
struct Shared {
    common: Rc<Common>,
    window: WindowId,
    /// A private window (its tabs use the ephemeral ui::PRIVATE session).
    private: bool,
    widgets: OnceCell<Widgets>,
    /// The tab the program last selected in this window.
    selected: Cell<Option<TabId>>,
    /// Whether the selected tab is loading (the Reload button stops it then).
    loading: Cell<bool>,
    /// Set while the edge itself changes the sidebar's model or selection,
    /// so the change is not reported as the user's.
    syncing: Cell<bool>,
    rows: sidebar::Rows,
    /// Set while the edge itself sets the shield, so it is not the user's toggle.
    shield_sync: Cell<bool>,
    /// The tab whose link hints show: its keys go to the program, not the
    /// page (hints.rs).
    hinting: Cell<Option<TabId>>,
}

impl std::ops::Deref for Shared {
    type Target = Common;
    fn deref(&self) -> &Common {
        &self.common
    }
}

impl Shared {
    /// A window's state, no widgets yet.
    fn new(common: &Rc<Common>, window: WindowId, private: bool) -> Rc<Shared> {
        Rc::new(Shared {
            common: Rc::clone(common),
            window,
            private,
            widgets: OnceCell::new(),
            selected: Cell::new(None),
            loading: Cell::new(false),
            syncing: Cell::new(false),
            rows: sidebar::Rows::default(),
            shield_sync: Cell::new(false),
            hinting: Cell::new(None),
        })
    }

    /// The window `tab` is in now (a tab moves between windows), else this
    /// one: what a view's signal handlers update.
    fn home(self: &Rc<Self>, tab: TabId) -> Rc<Shared> {
        let at = self.placement.borrow().get(&tab).copied();
        at.and_then(|w| self.windows.borrow().get(&w).cloned())
            .unwrap_or_else(|| Rc::clone(self))
    }
}

impl Shared {
    fn next_nonce(&self) -> u64 {
        let nonce = self.nonce.get() + 1;
        self.nonce.set(nonce);
        nonce
    }

    fn title_window(&self, title: &str) {
        if let Some(w) = self.widgets.get() {
            let title = if title.is_empty() {
                WINDOW_TITLE
            } else {
                title
            };
            // A private window says so in its title.
            if self.private {
                w.window.set_title(Some(&format!("{title} (private)")));
            } else {
                w.window.set_title(Some(title));
            }
        }
    }

    fn emit_for_selected(&self, event: impl FnOnce(TabId) -> UiEvent) {
        if let Some(id) = self.selected.get() {
            self.outbox.emit(event(id));
        }
    }

    /// The shield as the program last set it for the selected tab.
    fn show_shield(&self, on: bool) {
        if let Some(w) = self.widgets.get() {
            let (icon, tip) = if on { SHIELD_ON } else { SHIELD_OFF };
            self.shield_sync.set(true);
            w.shield.set_active(on);
            self.shield_sync.set(false);
            w.shield.set_icon_name(icon);
            w.shield.set_tooltip_text(Some(tip));
        }
    }

    /// Back and Forward as the program last said for `tab` (both off when
    /// it said nothing yet).
    fn show_history(&self, tab: TabId) {
        let (back, forward) = self.history.borrow().get(&tab).copied().unwrap_or_default();
        if let Some(w) = self.widgets.get() {
            w.back.set_sensitive(back);
            w.forward.set_sensitive(forward);
        }
    }

    fn show_loading(&self, loading: bool) {
        self.loading.set(loading);
        if let Some(w) = self.widgets.get() {
            let (icon, tip) = if loading {
                ("process-stop-symbolic", "Stop loading")
            } else {
                ("view-refresh-symbolic", "Reload")
            };
            w.reload.set_icon_name(icon);
            w.reload.set_tooltip_text(Some(tip));
        }
    }
}

/// The GTK thread's state. Only [`apply`] and the `activate` handler touch
/// it, both on the main thread.
struct Registry {
    app: gtk::Application,
    common: Rc<Common>,
    /// The window the commands that name no tab are for (InWindow).
    current: WindowId,
    /// Set once `activate` built the first window.
    activated: bool,
    /// One network session per container key ("" is Default), each made
    /// on first use.
    sessions: HashMap<String, NetworkSession>,
    /// The last Configure's third-party cookie rule, for sessions made later.
    block_third_party: Option<bool>,
    tabs: HashMap<TabId, WebView>,
    /// The address bar text and load progress per tab, shown on selection.
    addresses: HashMap<TabId, String>,
    progress: HashMap<TabId, f64>,
    /// Each window's sidebar rows.
    trees: HashMap<WindowId, sidebar::Tree>,
    /// Commands that arrived before the window existed, replayed on activate
    /// (the view settings, the first tab, its selection, the first tree).
    pending: Vec<UiCmd>,
    /// Keeps the application running after its window closes, until the
    /// root has finished and sent `Quit`.
    hold: Option<ApplicationHoldGuard>,
    /// Set by `Quit`: the program asked GTK to stop (and is finishing).
    quitting: bool,
}

thread_local! {
    static REGISTRY: RefCell<Option<Registry>> = const { RefCell::new(None) };
}

fn with_registry(f: impl FnOnce(&mut Registry)) {
    REGISTRY.with(|cell| match cell.borrow_mut().as_mut() {
        Some(reg) => f(reg),
        None => eprintln!("vwebbrowser: a window command arrived with no window registry"),
    });
}

/// One command, on the GTK thread. Commands that arrive before the window
/// exists (the root starts before `activate`) wait in `pending`.
fn apply(cmd: UiCmd) {
    with_registry(|reg| {
        if matches!(cmd, UiCmd::Quit) {
            reg.hold = None;
            reg.quitting = true;
            reg.app.quit();
        } else if !reg.activated {
            reg.pending.push(cmd);
        } else {
            command(reg, cmd);
        }
    });
}

fn view_of(reg: &Registry, tab: TabId) -> Option<WebView> {
    reg.tabs.get(&tab).cloned()
}

/// The window `at`'s state (None once it closed).
fn window_state(reg: &Registry, at: WindowId) -> Option<Rc<Shared>> {
    reg.common.windows.borrow().get(&at).cloned()
}

/// The window a command is for: the window of the tab it names, else the
/// last InWindow's.
fn target(reg: &Registry, cmd: &UiCmd) -> WindowId {
    tab_of(cmd)
        .and_then(|t| reg.common.placement.borrow().get(&t).copied())
        .unwrap_or(reg.current)
}

/// The tab a command names (a new tab's OpenTab or AdoptChild has no window
/// yet: it goes to the current one).
fn tab_of(cmd: &UiCmd) -> Option<TabId> {
    match cmd {
        UiCmd::OpenTab { id, .. } => Some(*id),
        UiCmd::TryClose(t)
        | UiCmd::CloseTab(t)
        | UiCmd::UnloadTab(t)
        | UiCmd::CaptureState(t)
        | UiCmd::Navigate(t, _)
        | UiCmd::Reload(t)
        | UiCmd::Stop(t)
        | UiCmd::GoBack(t)
        | UiCmd::GoForward(t)
        | UiCmd::GoToHistory(t, _)
        | UiCmd::Select(t)
        | UiCmd::SetAddress(t, _)
        | UiCmd::SetProgress(t, _)
        | UiCmd::AllowCertificate(t)
        | UiCmd::FindHints(t) => Some(*t),
        UiCmd::SetHistory { tab, .. }
        | UiCmd::SetBlocking { tab, .. }
        | UiCmd::SetBookmarked { tab, .. }
        | UiCmd::EditBookmark { tab, .. }
        | UiCmd::ShowSuggestions { tab, .. }
        | UiCmd::SetZoom { tab, .. }
        | UiCmd::SetMuted { tab, .. }
        | UiCmd::RestoreState { tab, .. }
        | UiCmd::FetchSource { tab, .. }
        | UiCmd::SetReaderable { tab, .. }
        | UiCmd::FetchArticle { tab, .. }
        | UiCmd::ShowErrorPage { tab, .. }
        | UiCmd::AskPermission { tab, .. }
        | UiCmd::ShowSitePanel { tab, .. }
        | UiCmd::ShowHints { tab, .. }
        | UiCmd::EndHints { tab, .. } => Some(*tab),
        _ => None,
    }
}

fn command(reg: &mut Registry, cmd: UiCmd) {
    let cmd = match cmd {
        UiCmd::OpenWindow { window, private } => return open_window(reg, window, private),
        UiCmd::InWindow(window) => {
            reg.current = window;
            return;
        }
        UiCmd::CloseWindow(window) => return close_window(reg, window),
        UiCmd::PresentWindow(window) => return present_window(reg, window),
        UiCmd::MoveTabs { tabs, window } => return move_tabs(reg, &tabs, window),
        other => other,
    };
    // Every window's toolbar and shortcuts follow these.
    if matches!(
        cmd,
        UiCmd::SetContainers(_) | UiCmd::SetKeymap(_) | UiCmd::ShowDownloads { .. }
    ) {
        let all: Vec<WindowId> = reg.common.windows.borrow().keys().copied().collect();
        for at in all {
            command_in(reg, at, cmd.clone());
        }
        return;
    }
    let at = target(reg, &cmd);
    command_in(reg, at, cmd);
}

/// PresentWindow: the window up and focused (a remote open landed in it).
fn present_window(reg: &Registry, window: WindowId) {
    if let Some(w) =
        window_state(reg, window).and_then(|s| s.widgets.get().map(|w| w.window.clone()))
    {
        w.present();
    }
}

/// A new window (OpenWindow), current from now on, with the keymap and
/// the containers in effect.
fn open_window(reg: &mut Registry, window: WindowId, private: bool) {
    let shared = Shared::new(&reg.common, window, private);
    let widgets = build_window(&reg.app, &shared);
    if let Some(table) = reg.common.keymap.borrow().as_ref() {
        bind(&widgets.keys, &shared, table);
    }
    if !private {
        widgets
            .containers
            .set(&shared, &reg.common.containers.borrow());
    }
    let win = widgets.window.clone();
    if shared.widgets.set(widgets).is_err() {
        return;
    }
    shared.title_window("");
    reg.common
        .windows
        .borrow_mut()
        .insert(window, Rc::clone(&shared));
    reg.trees.insert(window, sidebar::Tree::default());
    reg.current = window;
    win.present();
}

/// CloseWindow: the window goes (its tabs closed before). The private
/// session goes with the last private window: nothing of it is kept.
fn close_window(reg: &mut Registry, window: WindowId) {
    let gone = reg.common.windows.borrow_mut().remove(&window);
    reg.trees.remove(&window);
    let Some(shared) = gone else {
        return;
    };
    if let Some(w) = shared.widgets.get() {
        w.window.destroy();
    }
    let private_left = reg.common.windows.borrow().values().any(|s| s.private);
    if shared.private && !private_left {
        reg.sessions.remove(ui::PRIVATE);
    }
}

/// MoveTabs: each view leaves its window's stack for `window`'s, as it is
/// (same session: a move between private and normal is refused before).
fn move_tabs(reg: &mut Registry, tabs: &[TabId], window: WindowId) {
    let Some(to) = window_state(reg, window) else {
        return;
    };
    let Some(tw) = to.widgets.get() else {
        return;
    };
    for tab in tabs {
        let from = reg.common.placement.borrow().get(tab).copied();
        if let Some(src) = from.and_then(|f| window_state(reg, f)) {
            if src.selected.get() == Some(*tab) {
                src.selected.set(None);
            }
            if src.hinting.get() == Some(*tab) {
                src.hinting.set(None);
            }
            src.rows.forget(*tab);
            if let (Some(view), Some(sw)) = (view_of(reg, *tab), src.widgets.get()) {
                sw.stack.remove(&view);
            }
        }
        if let Some(view) = view_of(reg, *tab) {
            tw.stack.add_child(&view);
            if let Some(favicon) = view.favicon() {
                to.rows.set_favicon(*tab, Some(favicon));
            }
        }
        reg.common.placement.borrow_mut().insert(*tab, window);
    }
    tw.window.present();
}

fn command_in(reg: &mut Registry, at: WindowId, cmd: UiCmd) {
    let Some(shared) = window_state(reg, at) else {
        return;
    };
    let Some(w) = shared.widgets.get() else {
        return;
    };
    match cmd {
        UiCmd::OpenTab {
            id,
            url,
            load,
            container,
        } => {
            let view = open_tab(reg, &shared, w, id, &container);
            if load {
                view::load(&shared, &view, &url);
            }
        }
        UiCmd::AdoptChild { nonce, id } => adopt(reg, &shared, w, nonce, id),
        UiCmd::TryClose(tab) => match view_of(reg, tab) {
            // The page's beforeunload runs; its `close` is PageClosed.
            Some(view) => view.try_close(),
            None => shared.outbox.emit(UiEvent::PageClosed(tab)),
        },
        UiCmd::CloseTab(tab) => {
            if let Some(view) = reg.tabs.remove(&tab) {
                shared.tags.borrow_mut().remove(&view);
                w.stack.remove(&view);
            }
            reg.addresses.remove(&tab);
            shared.placement.borrow_mut().remove(&tab);
            reg.progress.remove(&tab);
            shared.history.borrow_mut().remove(&tab);
            shared.rows.forget(tab);
            shared.blocking.borrow_mut().forget(tab);
            permissions::forget(&shared, tab);
            if shared.selected.get() == Some(tab) {
                shared.selected.set(None);
            }
        }
        UiCmd::UnloadTab(tab) => match view_of(reg, tab) {
            Some(view) => probe_unload(&view, tab),
            None => shared.outbox.emit(UiEvent::Unloaded(tab)),
        },
        UiCmd::CaptureState(tab) => {
            if let Some(state) = view_of(reg, tab).as_ref().and_then(view::captured) {
                shared.outbox.emit(UiEvent::SessionState { tab, state });
            }
        }
        UiCmd::RestoreState { tab, url, state } => {
            if let Some(view) = view_of(reg, tab)
                && !view::restore(&shared, &view, &url, &state)
            {
                shared.outbox.emit(UiEvent::StateRefused(tab));
            }
        }
        UiCmd::Navigate(tab, url) => {
            if let Some(view) = view_of(reg, tab) {
                view::load(&shared, &view, &url);
            }
        }
        UiCmd::SetMuted { tab, muted } => {
            view_of(reg, tab).iter().for_each(|v| v.set_is_muted(muted))
        }
        UiCmd::Reload(tab) => view_of(reg, tab).iter().for_each(|v| v.reload()),
        UiCmd::Stop(tab) => view_of(reg, tab).iter().for_each(|v| v.stop_loading()),
        UiCmd::GoBack(tab) => view_of(reg, tab).iter().for_each(|v| v.go_back()),
        UiCmd::GoForward(tab) => view_of(reg, tab).iter().for_each(|v| v.go_forward()),
        UiCmd::GoToHistory(tab, steps) => view_of(reg, tab).iter().for_each(|v| {
            let item = v.back_forward_list().and_then(|l| l.nth_item(steps));
            if let Some(item) = item {
                v.go_to_back_forward_list_item(&item);
            }
        }),
        UiCmd::SetHistory { tab, back, forward } => {
            shared.history.borrow_mut().insert(tab, (back, forward));
            if shared.selected.get() == Some(tab) {
                shared.show_history(tab);
            }
        }
        UiCmd::Select(tab) => select(reg, &shared, w, tab),
        UiCmd::RenderTree(snap) => {
            sidebar::render(
                reg.trees.entry(at).or_default(),
                &snap,
                &w.selection,
                &shared,
            );
            let loading = shared
                .selected
                .get()
                .and_then(|id| reg.trees.get(&at).and_then(|t| t.row(id)))
                .is_some_and(|row| row.loading);
            shared.show_loading(loading);
        }
        UiCmd::SetAddress(tab, text) => {
            // Shown for the selected tab, unless the user is typing there.
            if shared.selected.get() == Some(tab) && !focus_within(&w.entry) {
                w.dropdown.set_text(&w.entry, &text);
            }
            if shared.selected.get() == Some(tab) {
                w.site.icon_for(&shared, &text);
            }
            reg.addresses.insert(tab, text);
        }
        UiCmd::SetProgress(tab, fraction) => {
            let fraction = fraction.unwrap_or(0.0);
            if shared.selected.get() == Some(tab) {
                w.entry.set_progress_fraction(fraction);
            }
            reg.progress.insert(tab, fraction);
        }
        UiCmd::FocusAddress => focus_address(&w.entry),
        UiCmd::Configure(config) => {
            view::configure_all(&shared, &config);
            view::spelling(&config);
            reg.block_third_party = Some(config.block_third_party_cookies);
            session(reg, "");
            for s in reg.sessions.values() {
                sitepanel::cookie_policy(s, config.block_third_party_cookies);
            }
        }
        UiCmd::LoadFilters(lists) => view::load_filters(&shared, lists),
        UiCmd::SetUserContent { group, items } => injection::set(&shared, group, items),
        UiCmd::CosmeticDone(host) => cosmetic::done(&shared, &host),
        UiCmd::SetBlocking { tab, enabled } => {
            view::set_blocking(&shared, view_of(reg, tab).as_ref(), tab, enabled);
            if shared.selected.get() == Some(tab) {
                shared.show_shield(enabled);
            }
            w.site.blocking_set(tab, enabled);
        }
        UiCmd::InternalPageResponse { request, html } => internal::respond(&shared, request, html),
        UiCmd::SetDownloadDestination { key, path } => {
            downloads::set_destination(&shared, key, &path)
        }
        UiCmd::AskDownloadDestination { key, folder, name } => {
            downloads::ask_destination(&shared, &w.window, key, &folder, &name)
        }
        UiCmd::CancelDownload(key) => downloads::cancel(&shared, key),
        UiCmd::StartDownload(uri) => {
            session(reg, "").download_uri(&uri);
        }
        UiCmd::OpenFile(path) => downloads::launch(&shared, &w.window, &path, false),
        UiCmd::ShowInFolder(path) => downloads::launch(&shared, &w.window, &path, true),
        UiCmd::ShowDownloads { active, progress } => {
            w.downloads.set_visible(active > 0);
            w.downloads_label.set_text(&match progress {
                Some(p) => format!("{active} · {}%", view::percent(p)),
                None => active.to_string(),
            });
        }
        UiCmd::SetBookmarked { tab, bookmarked } => {
            shared.stars.set(tab, bookmarked);
            if shared.selected.get() == Some(tab) {
                bookmarks::show(&w.star, bookmarked);
            }
        }
        UiCmd::EditBookmark {
            tab,
            id,
            title,
            folder,
            folders,
        } => {
            if shared.selected.get() == Some(tab) {
                bookmarks::edit(&shared, &w.star_popover, id, &title, folder, &folders);
            }
        }
        UiCmd::ShowSuggestions { tab, seq, items } => {
            // Only while the user is still typing in that tab's address bar.
            if shared.selected.get() == Some(tab) && focus_within(&w.entry) {
                w.dropdown.show(&w.entry, seq, items);
            }
        }
        UiCmd::SetZoom { tab, level } => view_of(reg, tab)
            .iter()
            .for_each(|v| v.set_zoom_level(level)),
        UiCmd::FetchSource { tab, request } => {
            pagetools::fetch_source(&shared, view_of(reg, tab), request)
        }
        UiCmd::SetReaderable { tab, on } => reader::set(&shared, tab, on),
        UiCmd::FetchArticle { tab, request } => {
            reader::fetch_article(&shared, view_of(reg, tab), request)
        }
        UiCmd::ShowErrorPage { tab, uri, html } => {
            if let Some(view) = view_of(reg, tab) {
                failures::show(&shared, &view, &uri, &html);
            }
        }
        UiCmd::AllowCertificate(tab) => {
            if let Some(view) = view_of(reg, tab) {
                failures::allow(&shared, &view);
            }
        }
        UiCmd::AskCredentials {
            key,
            title,
            message,
        } => failures::ask(&shared, &w.window, key, &title, &message),
        UiCmd::AskPermission {
            tab,
            nonce,
            message,
        } => permissions::ask(&shared, tab, nonce, message),
        UiCmd::ResolvePermission { nonce, allow } => permissions::resolve(&shared, nonce, allow),
        UiCmd::ShowSitePanel { tab, panel } => {
            if shared.selected.get() == Some(tab) {
                w.site.show(&shared, tab, &panel);
            }
        }
        UiCmd::ScriptsOff(hosts) => view::scripts_off(&shared, hosts),
        UiCmd::ClearSiteData { host, container } => {
            sitepanel::clear(&shared, &session(reg, &container), host)
        }
        UiCmd::ClearOnExit(keep) => {
            // Every container's jar: Default, each configured one, and any
            // other one a tab used this run.
            let keys = every_session(&shared, reg);
            let sessions = keys.iter().map(|k| session(reg, k)).collect();
            sitepanel::clear_except(&shared, sessions, keep)
        }
        UiCmd::ClearBrowsingData {
            tab,
            cookies,
            cache,
            span,
            done,
        } => {
            // Every session, as for ClearOnExit; the private one too when
            // a private window has it open.
            let keys = every_session(&shared, reg);
            let sessions = keys.iter().map(|k| session(reg, k)).collect();
            let types = sitepanel::data_types(cookies, cache);
            sitepanel::clear_span(&shared, sessions, types, span, tab, done)
        }
        UiCmd::SetContainers(list) => {
            shared
                .rows
                .set_colours(&list, reg.trees.entry(at).or_default().rows());
            if !shared.private {
                w.containers.set(&shared, &list);
            }
            *shared.containers.borrow_mut() = list;
            // A listed container's session connects as its proxy now says
            // (from its next request on); one no longer listed keeps the
            // proxy it had until its tabs close, never going direct.
            for (key, session) in &reg.sessions {
                if let Some(c) = shared.containers.borrow().iter().find(|c| &c.key == key) {
                    proxy_applied(session, &c.proxy);
                }
            }
        }
        UiCmd::AllowHttp(host) => {
            shared.http_allowed.borrow_mut().insert(host);
        }
        UiCmd::ShowPalette { seq, items } => w.palette.show(seq, items),
        UiCmd::FindHints(tab) => hints::find(&shared, view_of(reg, tab).as_ref(), tab),
        UiCmd::ShowHints { tab, labels, typed } => {
            hints::show(&shared, view_of(reg, tab).as_ref(), tab, &labels, &typed)
        }
        UiCmd::EndHints { tab, click } => {
            hints::end(&shared, view_of(reg, tab).as_ref(), tab, click)
        }
        UiCmd::SetKeymap(table) => {
            bind(&w.keys, &shared, &table);
            *shared.keymap.borrow_mut() = Some(table);
        }
        // Handled in `command` (and `apply`).
        UiCmd::OpenWindow { .. }
        | UiCmd::InWindow(_)
        | UiCmd::CloseWindow(_)
        | UiCmd::PresentWindow(_)
        | UiCmd::MoveTabs { .. }
        | UiCmd::Quit => {}
    }
}

/// Whether the page holds form input it has not sent: a field, box or
/// choice that differs from what the page loaded with. Run in its own
/// script world, so the page's scripts cannot see or answer it.
const DIRTY_FORMS: &str = "(() => { for (const e of document.querySelectorAll('input, textarea, select')) { \
    if (e.disabled) continue; \
    if (e.type === 'checkbox' || e.type === 'radio') { if (e.checked !== e.defaultChecked) return true; } \
    else if (e.tagName === 'SELECT') { for (const o of e.options) if (o.selected !== o.defaultSelected) return true; } \
    else if (e.type === 'file') { if (e.files && e.files.length > 0) return true; } \
    else if (!['hidden', 'submit', 'button', 'reset', 'image'].includes(e.type) && e.value !== e.defaultValue) return true; \
  } return false; })()";

/// UnloadTab: ask the page about form input first; the answer decides.
fn probe_unload(view: &WebView, tab: TabId) {
    let probed = view.downgrade();
    view.evaluate_javascript(
        DIRTY_FORMS,
        Some("vwebbrowser-unload"),
        None,
        None::<&gtk::gio::Cancellable>,
        move |answer| {
            // No answer (scripts off, a page between loads) keeps the page.
            let clean = answer.is_ok_and(|v| v.is_boolean() && !v.to_boolean());
            with_registry(|reg| unload_answered(reg, tab, probed.upgrade(), clean));
        },
    );
}

/// The probe's answer: a clean page whose tab is still in the background,
/// in the same view, loses its view; the tab keeps its address, favicon
/// and blocking switch. Its web process is ended too: dropped, WebKit would
/// keep it in its process cache (one per site, for reuse), and the memory
/// with it. Not for a view related to another (`create`): they may share
/// the process, and the other's page would crash; that view is dropped.
fn unload_answered(reg: &mut Registry, tab: TabId, probed: Option<WebView>, clean: bool) {
    let Some(shared) = window_state(reg, target(reg, &UiCmd::UnloadTab(tab))) else {
        return;
    };
    let same = probed.is_some() && view_of(reg, tab) == probed;
    let Some(w) = shared.widgets.get() else {
        return;
    };
    if !clean || !same || shared.selected.get() == Some(tab) {
        shared.outbox.emit(UiEvent::UnloadDeclined(tab));
        return;
    }
    if let Some(view) = reg.tabs.remove(&tab) {
        if let Some(tag) = shared.tags.borrow_mut().remove(&view) {
            tag.retire();
        }
        view.stop_loading();
        if !shared.related.borrow().contains(&tab) {
            view.terminate_web_process();
        }
        w.stack.remove(&view);
    }
    reg.progress.remove(&tab);
    shared.history.borrow_mut().remove(&tab);
    shared.outbox.emit(UiEvent::Unloaded(tab));
}

/// The keys of every network session there is or may be: Default, each
/// configured container's, and any other one a tab used this run (the
/// private one while it is open).
fn every_session(shared: &Shared, reg: &Registry) -> Vec<String> {
    let mut keys: Vec<String> = std::iter::once(String::new())
        .chain(shared.containers.borrow().iter().map(|c| c.key.clone()))
        .chain(reg.sessions.keys().cloned())
        .collect();
    keys.sort();
    keys.dedup();
    keys
}

/// The network session of the container `key` ("" Default; ui::PRIVATE the
/// private windows' ephemeral one), made on first
/// use with its downloads wired and the third-party cookie rule applied.
fn session(reg: &mut Registry, key: &str) -> NetworkSession {
    if let Some(session) = reg.sessions.get(key) {
        return session.clone();
    }
    // The private session keeps nothing on disk (cookies, storage, cache).
    let session = if key == ui::PRIVATE {
        private_session()
    } else {
        persistent_session(key)
    };
    if let Some(shared) = window_state(reg, reg.current)
        .or_else(|| reg.common.windows.borrow().values().next().cloned())
    {
        downloads::wire_session(&session, &shared, key == ui::PRIVATE);
    }
    if let Some(block) = reg.block_third_party {
        sitepanel::cookie_policy(&session, block);
    }
    proxy_applied(&session, &proxy_for(&reg.common.containers.borrow(), key));
    reg.sessions.insert(key.to_string(), session.clone());
    session
}

/// The proxy of the container `key`'s session (#508): the configured
/// one; the system's for Default, the private session and a container not
/// configured, which never take another container's proxy.
fn proxy_for(containers: &[Container], key: &str) -> Proxy {
    containers
        .iter()
        .find(|c| c.key == key)
        .map_or(Proxy::System, |c| c.proxy.clone())
}

/// The session connects as `proxy` says: WebKit's default mode (the
/// desktop's proxy settings), directly, or every request through the URI.
fn proxy_applied(session: &NetworkSession, proxy: &Proxy) {
    match proxy {
        Proxy::System => session.set_proxy_settings(NetworkProxyMode::Default, None),
        Proxy::NoProxy => session.set_proxy_settings(NetworkProxyMode::NoProxy, None),
        Proxy::Custom(uri) => {
            let settings = NetworkProxySettings::new(Some(uri), &[]);
            session.set_proxy_settings(NetworkProxyMode::Custom, Some(&settings));
        }
    }
}

/// The tab's view, made (in its container's session, with the shared
/// settings) and put in the stack if it is new.
fn open_tab(
    reg: &mut Registry,
    shared: &Rc<Shared>,
    w: &Widgets,
    tab: TabId,
    container: &str,
) -> WebView {
    if let Some(view) = view_of(reg, tab) {
        return view;
    }
    let session = session(reg, container);
    let view = WebView::builder()
        .network_session(&session)
        .user_content_manager(&view::content_manager(shared, Some(tab)))
        .settings(&view::settings_for(shared))
        .hexpand(true)
        .vexpand(true)
        .build();
    view::wire(&view, &view::Tag::bound(tab), shared);
    shared.placement.borrow_mut().insert(tab, shared.window);
    w.stack.add_child(&view);
    reg.tabs.insert(tab, view.clone());
    view
}

/// The view made for a `ChildRequested` is the tab `tab` from now on: what
/// it reported meanwhile goes out under that id.
fn adopt(reg: &mut Registry, shared: &Rc<Shared>, w: &Widgets, nonce: u64, tab: TabId) {
    let stashed = shared.stash.borrow_mut().remove(&nonce);
    let Some((view, tag)) = stashed else {
        eprintln!("vwebbrowser: no view waits for child request {nonce}");
        return;
    };
    w.stack.add_child(&view);
    reg.tabs.insert(tab, view.clone());
    shared.related.borrow_mut().insert(tab);
    shared.placement.borrow_mut().insert(tab, shared.window);
    if let Some(favicon) = view.favicon() {
        shared.rows.set_favicon(tab, Some(favicon));
    }
    tag.bind(tab, shared);
}

fn select(reg: &mut Registry, shared: &Rc<Shared>, w: &Widgets, tab: TabId) {
    let Some(view) = view_of(reg, tab) else {
        return;
    };
    // Another tab selected: the hints on the last one end.
    if let Some(hinted) = shared.hinting.get().filter(|t| *t != tab) {
        shared.outbox.emit(UiEvent::HintKey {
            tab: hinted,
            key: "Escape".to_string(),
        });
    }
    shared.selected.set(Some(tab));
    // A view made for `create` joins the stack hidden until ready-to-show.
    if view.is_visible() {
        w.stack.set_visible_child(&view);
        w.tools.retarget(&view);
    }
    let address = reg
        .addresses
        .get(&tab)
        .cloned()
        .or_else(|| view.uri().map(|u| u.to_string()))
        .unwrap_or_default();
    w.dropdown.close();
    w.dropdown.set_text(&w.entry, &address);
    w.site.close();
    w.site.icon_for(shared, &address);
    w.entry
        .set_progress_fraction(reg.progress.get(&tab).copied().unwrap_or(0.0));
    shared.title_window(&view.title().map(|t| t.to_string()).unwrap_or_default());
    shared.show_loading(
        reg.trees
            .get(&shared.window)
            .and_then(|t| t.row(tab))
            .is_some_and(|row| row.loading),
    );
    shared.show_shield(shared.blocking.borrow().is_on(tab));
    bookmarks::show(&w.star, shared.stars.is_on(tab));
    w.reader.set_visible(shared.readers.is_on(tab));
    shared.show_history(tab);
    permissions::show_for(shared, tab);
}

/// Whether the keyboard focus is in `widget` (an `Entry` focuses its inner
/// text widget, never itself).
fn focus_within(widget: &impl IsA<gtk::Widget>) -> bool {
    widget
        .root()
        .and_then(|root| root.focus())
        .is_some_and(|focus| &focus == widget.upcast_ref() || focus.is_ancestor(widget))
}

fn focus_address(entry: &gtk::Entry) {
    entry.grab_focus();
    entry.select_region(0, -1);
}

fn app_dir(base: PathBuf) -> PathBuf {
    base.join("vwebbrowser")
}

/// What every network session gets (Default, each container, private):
/// Intelligent Tracking Prevention, and no credential store. WebKit keeps a
/// persistent one by default (the desktop's keyring); the sign-in dialog
/// answers with `CredentialPersistence::None` and offers nothing to keep,
/// and with this a password cannot reach a store even so (#556).
fn hardened(session: NetworkSession) -> NetworkSession {
    session.set_itp_enabled(true);
    session.set_persistent_credential_storage_enabled(false);
    session
}

/// The private windows' session: ephemeral (WebKit keeps its cookies,
/// storage and cache in memory, gone with the session), hardened as every
/// session.
fn private_session() -> NetworkSession {
    hardened(NetworkSession::new_ephemeral())
}

/// Cookies, local storage, favicons and the HTTP cache under the XDG data
/// and cache directories, so they persist between runs: the container
/// `key`'s own directories (containers::dirs; Default's are the app's).
fn persistent_session(key: &str) -> NetworkSession {
    let (data, cache) = containers::dirs(
        &app_dir(glib::user_data_dir()),
        &app_dir(glib::user_cache_dir()),
        key,
    );
    stored_session(&data, &cache)
}

/// A session keeping its data under `data` and its HTTP cache under `cache`.
fn stored_session(data: &std::path::Path, cache: &std::path::Path) -> NetworkSession {
    let (data, cache) = (
        data.to_string_lossy().into_owned(),
        cache.to_string_lossy().into_owned(),
    );
    let session = NetworkSession::new(Some(&data), Some(&cache));
    if let Some(manager) = session.website_data_manager() {
        manager.set_favicons_enabled(true);
    }
    // Cookies stay in memory unless given a file: without it no site stays
    // logged in across a restart, "keep me logged in" or not (#488).
    if let Some(cookies) = session.cookie_manager() {
        let file = std::path::Path::new(&data).join("cookies.sqlite");
        cookies.set_persistent_storage(
            &file.to_string_lossy(),
            webkit6::CookiePersistentStorage::Sqlite,
        );
    }
    // The third-party cookie rule is the program's (Configure,
    // sitepanel::cookie_policy).
    hardened(session)
}

/// A keymap chord in GTK's trigger syntax; a letter matches either case
/// (`|` separates the alternatives).
fn trigger(chord: &Chord) -> String {
    let mods = format!(
        "{}{}{}",
        if chord.ctrl { "<Control>" } else { "" },
        if chord.shift { "<Shift>" } else { "" },
        if chord.alt { "<Alt>" } else { "" },
    );
    let key = chord.key.as_str();
    let letter = key.len() == 1 && key.chars().all(|c| c.is_ascii_alphabetic());
    if letter {
        format!(
            "{mods}{}|{mods}{}",
            key.to_ascii_lowercase(),
            key.to_ascii_uppercase()
        )
    } else {
        format!("{mods}{key}")
    }
}

/// What a keymap action does; false when the key is not ours this time
/// (it goes on to the focused widget or the page).
fn act(s: &Shared, action: Action) -> bool {
    match action {
        Action::NewTab => s.outbox.emit(UiEvent::NewTabRequested),
        Action::CloseTab => s.emit_for_selected(UiEvent::CloseRequested),
        Action::ReopenClosed => s.outbox.emit(UiEvent::ReopenClosedRequested),
        Action::NewWindow => s.outbox.emit(UiEvent::NewWindowRequested(false)),
        Action::NewPrivateWindow => s.outbox.emit(UiEvent::NewWindowRequested(true)),
        Action::FocusAddress => s.outbox.emit(UiEvent::FocusAddressRequested),
        Action::Reload => s.emit_for_selected(UiEvent::ReloadRequested),
        Action::Back => s.emit_for_selected(UiEvent::BackRequested),
        Action::Forward => s.emit_for_selected(UiEvent::ForwardRequested),
        // Nothing to list: the key goes on.
        Action::BackMenu => return historymenu::open_on(s, true),
        Action::ForwardMenu => return historymenu::open_on(s, false),
        Action::Home => s.emit_for_selected(UiEvent::HomeRequested),
        Action::NextTab => s.outbox.emit(UiEvent::NextTabRequested),
        Action::PrevTab => s.outbox.emit(UiEvent::PrevTabRequested),
        Action::SelectTab(n) => s.outbox.emit(UiEvent::SelectNthRequested(n)),
        Action::SelectLast => s.outbox.emit(UiEvent::SelectLastRequested),
        Action::Mute => s.emit_for_selected(UiEvent::MuteToggled),
        Action::Pin => s.emit_for_selected(UiEvent::PinToggled),
        Action::History => s.outbox.emit(UiEvent::HistoryRequested),
        Action::Shortcuts => s.outbox.emit(UiEvent::ShortcutsRequested),
        Action::Downloads => s.outbox.emit(UiEvent::DownloadsRequested),
        Action::ClearData => s.outbox.emit(UiEvent::ClearDataRequested),
        Action::Bookmark => s.emit_for_selected(UiEvent::BookmarkRequested),
        Action::Bookmarks => s.outbox.emit(UiEvent::BookmarksRequested),
        // Zoom and view source go through the program, the other page
        // tools stay here (gtk_edge/pagetools.rs).
        Action::ZoomIn => s.emit_for_selected(|id| UiEvent::ZoomRequested(id, ZoomStep::In)),
        Action::ZoomOut => s.emit_for_selected(|id| UiEvent::ZoomRequested(id, ZoomStep::Out)),
        Action::ZoomReset => s.emit_for_selected(|id| UiEvent::ZoomRequested(id, ZoomStep::Reset)),
        Action::Source => s.emit_for_selected(UiEvent::SourceRequested),
        Action::Reader => {
            if s.selected.get().is_some_and(|t| s.readers.is_on(t)) {
                s.emit_for_selected(UiEvent::ReaderRequested)
            }
        }
        Action::DownloadPage => s.emit_for_selected(UiEvent::DownloadPageRequested),
        Action::OpenExternally => s.emit_for_selected(UiEvent::OpenExternallyRequested),
        Action::SitePanel => s.emit_for_selected(UiEvent::SitePanelRequested),
        Action::Find => {
            if let Some(w) = s.widgets.get() {
                w.tools.open();
            }
        }
        Action::FindNext | Action::FindPrev => {
            if let Some(w) = s.widgets.get() {
                w.tools.step(&w.stack, action == Action::FindPrev);
            }
        }
        Action::Print => pagetools::print(s),
        Action::Fullscreen => pagetools::toggle_fullscreen(s),
        Action::Inspector => pagetools::inspector(s),
        // The permission bar's keys, while it shows a request.
        Action::Allow => return permissions::answer(s, true),
        Action::Deny => return permissions::answer(s, false),
        Action::Remember => return permissions::toggle_remember(s),
        Action::Escape => return pagetools::escape(s),
        Action::Palette => {
            return s.widgets.get().is_some_and(|w| w.palette.open(s, false));
        }
        Action::TabSearch => {
            return s.widgets.get().is_some_and(|w| w.palette.open(s, true));
        }
        Action::Hints => return hints::start(s, false),
        Action::HintsChild => return hints::start(s, true),
    }
    true
}

/// The window's two shortcut controllers, one per phase.
struct Keys {
    capture: gtk::ShortcutController,
    bubble: gtk::ShortcutController,
}

/// The window-wide shortcuts, built from the default keymap
/// (src/keymap.vlt): one controller per phase, so capture-phase keys reach
/// us before the page and bubble-phase keys only when the focused widget
/// left them. SetKeymap rebinds the same controllers (`bind`), so their
/// place among the window's controllers stays.
fn shortcuts(window: &gtk::ApplicationWindow, shared: &Rc<Shared>) -> Keys {
    let controller = |phase: gtk::PropagationPhase| {
        let c = gtk::ShortcutController::new();
        c.set_scope(gtk::ShortcutScope::Global);
        c.set_propagation_phase(phase);
        c
    };
    let keys = Keys {
        capture: controller(gtk::PropagationPhase::Capture),
        bubble: controller(gtk::PropagationPhase::Bubble),
    };
    bind(&keys, shared, &keymap::bindings());
    window.add_controller(keys.capture.clone());
    window.add_controller(keys.bubble.clone());
    keys
}

/// The mouse's side buttons: 8 goes back, 9 forward (#633).
fn side_button(button: u32) -> Option<fn(TabId) -> UiEvent> {
    match button {
        8 => Some(UiEvent::BackRequested),
        9 => Some(UiEvent::ForwardRequested),
        _ => None,
    }
}

/// Back and forward on the mouse's side buttons, for the selected tab,
/// anywhere in the window. Every button reaches it (button 0) in the capture
/// phase; it claims 8 and 9, so the page never sees them, and denies the
/// rest, so the sidebar's button-1 and button-2 gestures (#626, #632) and
/// the page's clicks go on as before.
fn side_buttons(shared: &Rc<Shared>) -> gtk::GestureClick {
    let click = gtk::GestureClick::builder()
        .button(0)
        .propagation_phase(gtk::PropagationPhase::Capture)
        .build();
    let s = Rc::clone(shared);
    click.connect_pressed(
        move |click, _, _, _| match side_button(click.current_button()) {
            Some(event) => {
                click.set_state(gtk::EventSequenceState::Claimed);
                s.emit_for_selected(event);
            }
            None => {
                click.set_state(gtk::EventSequenceState::Denied);
            }
        },
    );
    click
}

/// Every shortcut of `keys` replaced by one per binding of `table`.
fn bind(keys: &Keys, shared: &Rc<Shared>, table: &[keymap::Binding]) {
    for c in [&keys.capture, &keys.bubble] {
        while let Some(old) = c.item(0).and_downcast::<gtk::Shortcut>() {
            c.remove_shortcut(&old);
        }
    }
    let (capture, bubble) = (&keys.capture, &keys.bubble);
    for b in table {
        if b.keys.is_empty() && b.aliases.is_empty() {
            continue;
        }
        let triggers: Vec<String> = b.keys.iter().chain(&b.aliases).map(trigger).collect();
        let s = Rc::clone(shared);
        let action = b.action;
        let shortcut = gtk::Shortcut::new(
            gtk::ShortcutTrigger::parse_string(&triggers.join("|")),
            Some(gtk::CallbackAction::new(move |_, _| {
                // While link hints show, every key is theirs (hints.rs).
                if s.hinting.get().is_none() && act(&s, action) {
                    glib::Propagation::Stop
                } else {
                    glib::Propagation::Proceed
                }
            })),
        );
        match b.phase {
            Phase::Capture => capture.add_shortcut(shortcut),
            Phase::Bubble => bubble.add_shortcut(shortcut),
        }
    }
}

fn visible_view(stack: &gtk::Stack) -> Option<WebView> {
    stack.visible_child().and_downcast::<WebView>()
}

fn build_window(app: &gtk::Application, shared: &Rc<Shared>) -> Widgets {
    let window = gtk::ApplicationWindow::builder()
        .application(app)
        .title(WINDOW_TITLE)
        .default_width(1280)
        .default_height(800)
        .build();
    let (sidebar, selection) = sidebar::build(shared);

    let back = gtk::Button::from_icon_name("go-previous-symbolic");
    back.set_tooltip_text(Some("Back"));
    let forward = gtk::Button::from_icon_name("go-next-symbolic");
    forward.set_tooltip_text(Some("Forward"));
    // Off until the selected tab has history (SetHistory).
    back.set_sensitive(false);
    forward.set_sensitive(false);
    let reload = gtk::Button::from_icon_name("view-refresh-symbolic");
    reload.set_tooltip_text(Some("Reload"));
    // The shield: ad and tracker blocking for the selected tab's site.
    let shield = gtk::ToggleButton::builder()
        .icon_name(SHIELD_ON.0)
        .tooltip_text(SHIELD_ON.1)
        .active(true)
        .build();
    // The downloads indicator: active downloads and their progress; it
    // opens vwb:downloads, as Ctrl+J does.
    let downloads_label = gtk::Label::new(None);
    let downloads_box = gtk::Box::new(gtk::Orientation::Horizontal, 4);
    downloads_box.append(&gtk::Image::from_icon_name("folder-download-symbolic"));
    downloads_box.append(&downloads_label);
    let downloads = gtk::Button::builder()
        .child(&downloads_box)
        .tooltip_text("Downloads (Ctrl+J)")
        .visible(false)
        .build();
    // The star: whether the selected tab's page is bookmarked; Ctrl+D.
    let (star, star_popover) = bookmarks::star();
    // The reader button: the page's article (reader.rs); Ctrl+Alt+R.
    let reader = reader::button();
    let entry = gtk::Entry::builder()
        .hexpand(true)
        .placeholder_text("Search or enter an address")
        .input_purpose(gtk::InputPurpose::Url)
        .build();
    let toolbar = gtk::Box::builder()
        .orientation(gtk::Orientation::Horizontal)
        .spacing(4)
        .margin_top(4)
        .margin_bottom(4)
        .margin_start(4)
        .margin_end(4)
        .build();
    toolbar.append(&back);
    toolbar.append(&forward);
    toolbar.append(&reload);
    // The site-info button: the per-site panel (sitepanel.rs).
    let site = sitepanel::Panel::build(shared);
    toolbar.append(site.button());
    toolbar.append(&entry);
    toolbar.append(&star);
    toolbar.append(&reader);
    // The container menu (hidden with none configured); the shield stays
    // the last button (the VM test clicks it at the top right).
    let containers = containers::Menu::build();
    toolbar.append(containers.button());
    toolbar.append(&downloads);
    toolbar.append(&shield);
    let stack = gtk::Stack::builder().hexpand(true).vexpand(true).build();
    let tools = pagetools::PageTools::build(
        &stack,
        vec![sidebar.clone().upcast(), toolbar.clone().upcast()],
    );
    let content = gtk::Box::new(gtk::Orientation::Vertical, 0);
    content.append(&toolbar);
    content.append(tools.bar());
    let permission_bar = permissions::Bar::build(shared);
    content.append(permission_bar.widget());
    content.append(&stack);
    let paned = gtk::Paned::builder()
        .orientation(gtk::Orientation::Horizontal)
        .start_child(&sidebar)
        .end_child(&content)
        .position(260)
        .resize_start_child(false)
        .shrink_start_child(false)
        .build();
    window.set_child(Some(&paned));

    let s = Rc::clone(shared);
    back.connect_clicked(move |_| s.emit_for_selected(UiEvent::BackRequested));
    let s = Rc::clone(shared);
    forward.connect_clicked(move |_| s.emit_for_selected(UiEvent::ForwardRequested));
    let history = historymenu::Menus::build(shared, &back, &forward);
    let s = Rc::clone(shared);
    reload.connect_clicked(move |_| {
        if s.loading.get() {
            s.emit_for_selected(UiEvent::StopRequested)
        } else {
            s.emit_for_selected(UiEvent::ReloadRequested)
        }
    });
    let s = Rc::clone(shared);
    downloads.connect_clicked(move |_| s.outbox.emit(UiEvent::DownloadsRequested));
    let s = Rc::clone(shared);
    star.connect_clicked(move |_| s.emit_for_selected(UiEvent::BookmarkRequested));
    let s = Rc::clone(shared);
    reader.connect_clicked(move |_| s.emit_for_selected(UiEvent::ReaderRequested));
    // The program stores the switch for the site and answers SetBlocking.
    let s = Rc::clone(shared);
    shield.connect_toggled(move |button| {
        if !s.shield_sync.get() {
            let on = button.is_active();
            s.emit_for_selected(move |id| UiEvent::BlockingToggled(id, on));
        }
    });
    // The dropdown (suggest.rs): every edit the user makes is numbered and
    // reported; the program answers with ShowSuggestions.
    let dropdown = suggest::Dropdown::new(&entry);
    let s = Rc::clone(shared);
    entry.connect_changed(move |entry| {
        let Some(w) = s.widgets.get() else {
            return;
        };
        if w.dropdown.muted() || !focus_within(entry) {
            return;
        }
        let seq = w.dropdown.edited();
        let text = entry.text().to_string();
        s.emit_for_selected(move |tab| UiEvent::AddressTyping { tab, seq, text });
    });
    // Up and Down move the dropdown's selection while it is open.
    let keys = gtk::EventControllerKey::new();
    keys.set_propagation_phase(gtk::PropagationPhase::Capture);
    let s = Rc::clone(shared);
    keys.connect_key_pressed(move |_, key, _, _| {
        let Some(w) = s.widgets.get().filter(|w| w.dropdown.is_open()) else {
            return glib::Propagation::Proceed;
        };
        match key {
            gtk::gdk::Key::Down => w.dropdown.moved(true),
            gtk::gdk::Key::Up => w.dropdown.moved(false),
            _ => return glib::Propagation::Proceed,
        }
        glib::Propagation::Stop
    });
    entry.add_controller(keys);
    // Leaving the address bar closes the dropdown.
    let leave = gtk::EventControllerFocus::new();
    let s = Rc::clone(shared);
    leave.connect_leave(move |_| {
        if let Some(w) = s.widgets.get() {
            w.dropdown.close();
        }
    });
    entry.add_controller(leave);
    // A click on a row opens it.
    let (s, page) = (Rc::clone(shared), stack.clone());
    dropdown.list.connect_row_activated(move |_, row| {
        let Some(w) = s.widgets.get() else {
            return;
        };
        let choice = w.dropdown.at(row.index());
        w.dropdown.close();
        if let Some(item) = choice {
            s.emit_for_selected(move |id| suggest::event_for(id, &item));
            if let Some(view) = visible_view(&page) {
                view.grab_focus();
            }
        }
    });
    // Enter: the selected suggestion, else the program decides what the
    // text means; the focus goes to the page, so the address bar follows
    // the navigation again.
    let (s, page) = (Rc::clone(shared), stack.clone());
    entry.connect_activate(move |entry| {
        let choice = s.widgets.get().and_then(|w| {
            let c = w.dropdown.chosen();
            w.dropdown.close();
            c
        });
        match choice {
            Some(item) => s.emit_for_selected(move |id| suggest::event_for(id, &item)),
            None => {
                let input = entry.text().to_string();
                s.emit_for_selected(move |id| UiEvent::AddressEntered(id, input));
            }
        }
        if let Some(view) = visible_view(&page) {
            view.grab_focus();
        }
    });
    // Escape in the address bar: the dropdown closes, and the page's own
    // address is back.
    let escape = gtk::ShortcutController::new();
    let (s, page) = (Rc::clone(shared), stack.clone());
    escape.add_shortcut(gtk::Shortcut::new(
        gtk::ShortcutTrigger::parse_string("Escape"),
        Some(gtk::CallbackAction::new(move |widget, _| {
            if let (Some(entry), Some(w)) = (widget.downcast_ref::<gtk::Entry>(), s.widgets.get()) {
                let uri = visible_view(&page)
                    .and_then(|v| v.uri())
                    .map(|u| u.to_string())
                    .unwrap_or_default();
                w.dropdown.close();
                w.dropdown.set_text(entry, &uri);
                entry.select_region(0, -1);
            }
            glib::Propagation::Stop
        })),
    ));
    entry.add_controller(escape);

    let palette = palette::Palette::new(&entry);
    palette::wire(&palette, shared);
    // Hint mode's keys first, then the shortcuts.
    hints::keys(&window, shared);
    let keys = shortcuts(&window, shared);
    window.add_controller(side_buttons(shared));
    let s = Rc::clone(shared);
    window.connect_close_request(move |_| {
        // The last window closing ends the program. Another one stays
        // until the program closed its tabs (each page asked first) and
        // sends CloseWindow.
        if s.windows.borrow().len() > 1 {
            s.outbox.emit(UiEvent::WindowCloseRequested(s.window));
            glib::Propagation::Stop
        } else {
            // Every tab's history first, so the session saved after keeps
            // where each page was scrolled (#710).
            view::capture_all(&s);
            s.outbox.emit(UiEvent::WindowClosed);
            glib::Propagation::Proceed
        }
    });
    // The events that name no tab (Ctrl+T, Ctrl+J, ...) are for the window
    // the user is in.
    let s = Rc::clone(shared);
    window.connect_is_active_notify(move |window| {
        if window.is_active() {
            s.outbox.emit(UiEvent::WindowFocused(s.window));
        }
    });

    Widgets {
        window,
        stack,
        entry,
        back,
        forward,
        history,
        reload,
        shield,
        star,
        star_popover,
        reader,
        dropdown,
        downloads,
        downloads_label,
        selection,
        tools,
        containers,
        permission_bar,
        site,
        palette,
        keys,
    }
}

fn activate(app: &gtk::Application) {
    let unbuilt = REGISTRY.with(|cell| {
        let guard = cell.borrow();
        let reg = guard.as_ref()?;
        if reg.activated {
            return None;
        }
        window_state(reg, WindowId { id: 1 })
    });
    let Some(shared) = unbuilt else {
        return;
    };
    internal::register(&shared);
    let widgets = build_window(app, &shared);
    let window = widgets.window.clone();
    if shared.widgets.set(widgets).is_err() {
        return;
    }
    let pending = REGISTRY.with(|cell| {
        cell.borrow_mut()
            .as_mut()
            .map(|reg| {
                reg.activated = true;
                std::mem::take(&mut reg.pending)
            })
            .unwrap_or_default()
    });
    for cmd in pending {
        apply(cmd);
    }
    window.present();
}

/// The application, unique on the session bus: the first instance owns
/// APP_ID, and a later one is remote (its `run_with_args` hands its argv to
/// the first one's `command_line` and returns that one's status). With no
/// session bus GApplication runs it as an instance of its own; a bus that
/// refuses the registration gets a non-unique one.
fn application() -> gtk::Application {
    let unique = gtk::Application::builder()
        .application_id(APP_ID)
        .flags(gtk::gio::ApplicationFlags::HANDLES_COMMAND_LINE)
        .build();
    match unique.register(None::<&gtk::gio::Cancellable>) {
        Ok(()) => unique,
        Err(e) => {
            eprintln!("vwebbrowser: not single instance ({e}); running on its own");
            gtk::Application::builder()
                .application_id(APP_ID)
                .flags(
                    gtk::gio::ApplicationFlags::HANDLES_COMMAND_LINE
                        | gtk::gio::ApplicationFlags::NON_UNIQUE,
                )
                .build()
        }
    }
}

/// A command line, in the first instance. Its own (main.rs parsed it, the
/// root has its address) builds the window. Another invocation's becomes
/// RemoteOpen, parsed by the same `start_of`: 0 once queued, 1 while this
/// instance is quitting (the tabs would be lost), 2 for a usage error.
/// Only this handler sends RemoteOpen; no page can.
fn command_line(app: &gtk::Application, line: &gtk::gio::ApplicationCommandLine) -> glib::ExitCode {
    if !line.is_remote() {
        app.activate();
        return glib::ExitCode::SUCCESS;
    }
    let args: Vec<String> = line
        .arguments()
        .iter()
        .map(|a| a.to_string_lossy().into_owned())
        .collect();
    let launch = match app::start_of(&args) {
        Ok(app::Start::Browse(launch)) => launch,
        // main.rs answers --help before it gets here.
        Ok(app::Start::Help) => return glib::ExitCode::SUCCESS,
        Err(_) => return glib::ExitCode::from(2),
    };
    let mut status = glib::ExitCode::FAILURE;
    with_registry(|reg| {
        if !reg.quitting {
            reg.common.outbox.emit(UiEvent::RemoteOpen {
                urls: launch.urls,
                new_window: launch.new_window,
            });
            status = glib::ExitCode::SUCCESS;
        }
    });
    status
}

/// The program: the root on tokio, GTK on this (the main) thread, and the
/// root's exit as the process's (id_effect_cli's contract: 0 / 1 / 101 / 130).
/// `args` is the whole command line, for GApplication: a second invocation
/// hands it to the first and exits with the first one's answer, before any
/// runtime, state or window of its own exists.
pub fn run(launch: app::Launch, args: &[String]) -> ExitCode {
    let app = application();
    if app.is_remote() {
        let status = app.run_with_args(args);
        if status != glib::ExitCode::SUCCESS {
            eprintln!(
                "vwebbrowser: the running instance did not open it (it is closing?); try again"
            );
        }
        return status.into();
    }
    let runtime = match TokioRuntime::new_multi_thread() {
        Ok(rt) => rt,
        Err(e) => {
            eprintln!("vwebbrowser: cannot start the effect runtime: {e}");
            return ExitCode::from(1);
        }
    };
    let events = ui::new_events();
    let live = Ui(Arc::new(GtkUi));

    app.connect_activate(activate);
    app.connect_command_line(command_line);
    let hold = app.hold();
    let common = Rc::new(Common {
        outbox: Outbox {
            events: events.clone(),
            runtime: runtime.clone(),
        },
        config: RefCell::new(None),
        inspecting: Cell::new(false),
        scripts_off: RefCell::new(HashSet::new()),
        nonce: Cell::new(0),
        stash: RefCell::new(HashMap::new()),
        blocking: RefCell::new(view::Blocking::default()),
        injection: RefCell::default(),
        cosmetic: RefCell::default(),
        stars: bookmarks::Stars::default(),
        readers: reader::Readers::default(),
        history: RefCell::default(),
        auths: RefCell::default(),
        permissions: permissions::Pending::default(),
        tags: RefCell::new(HashMap::new()),
        related: RefCell::new(HashSet::new()),
        requests: RefCell::new(HashMap::new()),
        downloads: downloads::Downloads::default(),
        http_allowed: RefCell::new(HashSet::new()),
        overridden: RefCell::new(HashSet::new()),
        containers: RefCell::new(Vec::new()),
        keymap: RefCell::new(None),
        windows: RefCell::new(HashMap::new()),
        placement: RefCell::new(HashMap::new()),
    });
    // The first window's state; `activate` builds its widgets.
    let first = WindowId { id: 1 };
    common
        .windows
        .borrow_mut()
        .insert(first, Shared::new(&common, first, false));
    REGISTRY.with(|cell| {
        *cell.borrow_mut() = Some(Registry {
            app: app.clone(),
            common,
            current: first,
            activated: false,
            sessions: HashMap::new(),
            block_third_party: None,
            tabs: HashMap::new(),
            addresses: HashMap::new(),
            progress: HashMap::new(),
            trees: HashMap::from([(first, sidebar::Tree::default())]),
            pending: Vec::new(),
            hold: Some(hold),
            quitting: false,
        })
    });

    // A daemon root fiber on the tokio executor (so it runs inside tokio's
    // context), with its handle kept: if GTK stops on its own, the root is
    // interrupted and its finalizers run.
    // Tab machines run as processes on the same tokio executor.
    let node = ProcessNode::on_runtime(NodeName::new("vwebbrowser"), runtime.runtime().clone());
    let root = app::program(launch.urls.first().cloned())
        .provide_layer(app::live_layer(live, events, node));
    let fiber = runtime.fork(root);

    // The addresses after the first open as a remote open's would (the
    // first window is new anyway: --new-window changes nothing here).
    if let Some(rest) = launch.urls.get(1..).filter(|rest| !rest.is_empty()) {
        with_registry(|reg| {
            reg.common.outbox.emit(UiEvent::RemoteOpen {
                urls: rest.to_vec(),
                new_window: false,
            });
        });
    }

    // HANDLES_COMMAND_LINE: GApplication never opens the arguments as
    // files; `command_line` gets them.
    app.run_with_args(args);

    // `Quit` is sent from the root's own finalizer, before the layers are
    // released (the State store closes its database after it): a program
    // that asked to quit is left to finish, never interrupted (exit 130).
    let asked = REGISTRY.with(|cell| cell.borrow().as_ref().is_some_and(|reg| reg.quitting));
    if !asked && !fiber.is_done() {
        fiber.interrupt_now();
    }
    let exit = runtime.block_on(fiber.join_future());
    REGISTRY.with(|cell| cell.borrow_mut().take());
    if let Exit::Failure(cause) = &exit {
        eprintln!("vwebbrowser: {cause:?}");
    }
    id_effect_cli::exit_code_for_exit(exit)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn side_buttons_go_back_and_forward_and_no_other_button_does() {
        let t = TabId { id: 4 };
        assert_eq!(
            side_button(8).map(|e| e(t)),
            Some(UiEvent::BackRequested(t))
        );
        assert_eq!(
            side_button(9).map(|e| e(t)),
            Some(UiEvent::ForwardRequested(t))
        );
        for other in [0, 1, 2, 3, 10] {
            assert!(side_button(other).is_none(), "button {other}");
        }
    }

    #[test]
    fn no_network_session_keeps_credentials() {
        // A container's stored session (Default's is the same constructor)
        // and the private one (#556).
        let dir = std::env::temp_dir().join(format!("vwb-test-session-{}", std::process::id()));
        let stored = stored_session(&dir.join("data"), &dir.join("cache"));
        for session in [stored, private_session()] {
            assert!(!session.is_persistent_credential_storage_enabled());
            assert!(session.is_itp_enabled());
        }
        let _ = std::fs::remove_dir_all(&dir);
    }

    fn chord(ctrl: bool, shift: bool, alt: bool, key: &str) -> Chord {
        Chord {
            ctrl,
            shift,
            alt,
            key: key.to_owned(),
        }
    }

    #[test]
    fn a_chord_is_gtk_trigger_syntax_and_a_letter_matches_either_case() {
        assert_eq!(
            trigger(&chord(true, true, false, "t")),
            "<Control><Shift>t|<Control><Shift>T"
        );
        assert_eq!(trigger(&chord(false, false, true, "a")), "<Alt>a|<Alt>A");
        assert_eq!(
            trigger(&chord(true, false, false, "Page_Down")),
            "<Control>Page_Down"
        );
        assert_eq!(trigger(&chord(false, false, false, "F5")), "F5");
        assert_eq!(trigger(&chord(true, false, false, "1")), "<Control>1");
    }

    /// The README's table under "## Shortcuts", one line per row.
    fn readme_table(readme: &str) -> String {
        let after = readme
            .split_once("\n## Shortcuts\n")
            .map(|(_, rest)| rest)
            .expect("the README has a Shortcuts section");
        after
            .lines()
            .skip_while(|l| !l.starts_with('|'))
            .take_while(|l| l.starts_with('|'))
            .map(|l| format!("{l}\n"))
            .collect()
    }

    #[test]
    fn the_readme_shortcut_table_is_the_keymap() {
        let readme = include_str!("../README.md");
        let want = keymap::table(&keymap::bindings());
        assert_eq!(
            readme_table(readme),
            want,
            "README.md's Shortcuts table differs from src/keymap.vlt; paste this table:\n{want}"
        );
    }

    /// keymap.vlt's accelerator grammar is the one source of truth for
    /// `[keys]`; every key it accepts must be a key GDK knows, so each
    /// accepted chord becomes a trigger.
    #[test]
    fn every_key_name_a_remap_accepts_is_a_gdk_key() {
        let mut names: Vec<String> = keymap::KEY_NAMES.iter().map(|n| n.to_string()).collect();
        names.extend((1..=24).map(|n| format!("F{n}")));
        names.extend(('a'..='z').chain('0'..='9').map(String::from));
        for name in names {
            let chord = keymap::chord_of(&format!("Ctrl+{name}")).expect("accepted");
            assert!(
                gtk::gdk::Key::from_name(&chord.key).is_some(),
                "{name} is accepted by keymap::chord_of but GDK has no key {}",
                chord.key
            );
        }
    }

    #[test]
    fn the_readme_names_every_remappable_action() {
        let readme = include_str!("../README.md");
        for b in keymap::bindings() {
            let name = keymap::name_of(b.action);
            assert!(
                readme.contains(&format!("`{name}`")),
                "README.md does not name the action `{name}`"
            );
        }
    }
}
