//! One web view's wiring: WebKit's signals become `UiEvent`s.
//!
//! Handlers reach the effect world through the [`Outbox`](super::Outbox) and
//! read the edge's [`Shared`] state, never the registry: a WebKit call made
//! while a command is being applied may emit a signal synchronously.

use std::cell::RefCell;
use std::collections::HashSet;
use std::rc::Rc;
use std::time::Instant;

use gtk::{gio, glib};
use gtk4 as gtk;
use webkit6::prelude::*;
use webkit6::{
    BackForwardListItem, HardwareAccelerationPolicy, LoadEvent, NavigationPolicyDecision,
    NavigationType, PolicyDecision, PolicyDecisionType, UserContentFilter, UserContentFilterStore,
    UserContentManager, WebView, WebViewSessionState,
};

use super::{Shared, failures, internal};
use crate::pages::{self, Gate};
use crate::ui::{FilterList, LinkTarget, TabId, UiEvent, ViewConfig};

/// An event for a tab whose id may not be known yet.
type Pending = Box<dyn FnOnce(TabId) -> UiEvent>;

/// The most events a view that has not been adopted yet keeps for the
/// program; later ones are dropped.
const WAITING_CAP: usize = 256;

/// Where a view's events go: to its tab or, for a view made for `create`
/// that the program has not adopted yet, into a queue replayed on adoption
/// (so the child's first `LoadStarted` is not lost).
#[derive(Default)]
pub(super) struct Slot {
    id: Option<TabId>,
    waiting: Vec<Pending>,
    gate: Gatekeeper,
    /// The certificate and address of the view's last TLS failure, for a
    /// Proceed (`AllowCertificate`).
    tls: Option<(gio::TlsCertificate, String)>,
    /// The view was unloaded: what it still says (as it goes) is dropped.
    retired: bool,
}

/// What the view's committed page may do through the gate.
#[derive(Debug, Default, Clone, Copy, PartialEq, Eq)]
enum Trust {
    /// A web page: no internal page, no action.
    #[default]
    Web,
    /// An internal (`vwb:`) page: its links and actions.
    Internal,
    /// An error page the browser generated (errorpages.vlt), shown under
    /// the address that failed: its own `vwb-action:error/…` links only.
    Generated,
}

/// What the internal-pages gate (`pages::gate`) knows about one view: what
/// its committed page is trusted with, the internal page the browser itself
/// last asked it to load, the one navigation the gate admitted (which the
/// `vwb` scheme handler serves once), and the error page the browser is
/// showing in place of an address (`generate`), whose load the program
/// does not hear about: the tab stays failed.
#[derive(Debug, Default, Clone, PartialEq, Eq)]
pub(super) struct Gatekeeper {
    trust: Trust,
    asked: Option<String>,
    admitted: Option<String>,
    generated: Option<String>,
    generating: bool,
}

impl Gatekeeper {
    /// The browser shows a page it generated in place of `uri` (an error
    /// page, `load_alternate_html`): the next load is that page.
    pub(super) fn generate(&mut self, uri: &str) {
        self.generated = Some(uri.to_string());
        self.generating = false;
    }

    /// A load started; true when it is the generated page's (hidden from
    /// the program). A second start is another load, which supersedes it.
    pub(super) fn started(&mut self) -> bool {
        if self.generated.is_some() && !self.generating {
            self.generating = true;
            true
        } else {
            self.generated = None;
            self.generating = false;
            false
        }
    }

    /// The page committed; true when it is the generated page (hidden).
    /// Only a commit of exactly the address it was generated for is that
    /// page: anything else is judged by its own address, so a web page that
    /// commits instead is never trusted. Internal pages are trusted.
    pub(super) fn committed(&mut self, uri: &str) -> bool {
        if self.generated.take().is_some_and(|g| g == uri) {
            self.trust = Trust::Generated;
            self.generating = true;
            true
        } else {
            self.generating = false;
            self.trust = if pages::is_internal(uri) {
                Trust::Internal
            } else {
                Trust::Web
            };
            false
        }
    }

    /// Whether the generated page's load is under way (its events hidden).
    pub(super) fn generating(&self) -> bool {
        self.generating
    }

    /// A load finished; true when it was the generated page's (hidden).
    pub(super) fn finished(&mut self) -> bool {
        std::mem::take(&mut self.generating)
    }

    /// Whether the committed page may go to `target` as a trusted page.
    fn trusted_for(&self, target: &str) -> bool {
        match self.trust {
            Trust::Web => false,
            Trust::Internal => true,
            Trust::Generated => {
                pages::action_of(target).is_some_and(|a| a.page == crate::errorpages::PAGE)
            }
        }
    }

    /// The browser loads `uri` in this view (the address bar, Ctrl+J).
    pub(super) fn ask(&mut self, uri: &str) {
        self.asked = pages::page_of(uri);
    }

    /// The verdict on a navigation to `target`. The browser's own ask is
    /// spent by the first navigation that follows it; a `Load` is admitted
    /// for the scheme handler.
    pub(super) fn decide(&mut self, target: &str, back_forward: bool) -> Gate {
        let page = pages::page_of(target);
        let asked = self.asked.take().is_some_and(|a| Some(a) == page) || back_forward;
        let verdict = pages::gate(target, self.trusted_for(target), asked);
        if verdict == Gate::Load {
            self.admitted = page;
        }
        verdict
    }

    /// Whether a scheme request for `uri` is the navigation the gate
    /// admitted (once: the admission is spent).
    pub(super) fn serve(&mut self, uri: &str) -> bool {
        let page = pages::page_of(uri);
        page.is_some() && self.admitted.take() == page
    }
}

impl Slot {
    pub(super) fn bound(id: TabId) -> Self {
        Slot {
            id: Some(id),
            waiting: Vec::new(),
            gate: Gatekeeper::default(),
            tls: None,
            retired: false,
        }
    }

    pub(super) fn id(&self) -> Option<TabId> {
        self.id
    }

    /// The event now if the tab is known, else it waits.
    pub(super) fn route(
        &mut self,
        event: impl FnOnce(TabId) -> UiEvent + 'static,
    ) -> Option<UiEvent> {
        if self.retired {
            return None;
        }
        match self.id {
            Some(id) => Some(event(id)),
            None => {
                if self.waiting.len() < WAITING_CAP {
                    self.waiting.push(Box::new(event));
                }
                None
            }
        }
    }

    /// The view is the tab `id` from now on: the waiting events, oldest first.
    pub(super) fn bind(&mut self, id: TabId) -> Vec<UiEvent> {
        self.id = Some(id);
        std::mem::take(&mut self.waiting)
            .into_iter()
            .map(|event| event(id))
            .collect()
    }
}

/// A view's [`Slot`], shared by its signal handlers.
#[derive(Clone, Default)]
pub(super) struct Tag(Rc<RefCell<Slot>>);

impl Tag {
    pub(super) fn bound(id: TabId) -> Self {
        Tag(Rc::new(RefCell::new(Slot::bound(id))))
    }

    pub(super) fn id(&self) -> Option<TabId> {
        self.0.borrow().id()
    }

    /// The view's gate state, briefly (never held across an emit).
    pub(super) fn gate<R>(&self, f: impl FnOnce(&mut Gatekeeper) -> R) -> R {
        f(&mut self.0.borrow_mut().gate)
    }

    /// Keep the view's last TLS failure (its certificate and address).
    pub(super) fn tls_failed(&self, certificate: gio::TlsCertificate, uri: String) {
        self.0.borrow_mut().tls = Some((certificate, uri));
    }

    /// The view's last TLS failure, once.
    pub(super) fn take_tls_failure(&self) -> Option<(gio::TlsCertificate, String)> {
        self.0.borrow_mut().tls.take()
    }

    pub(super) fn emit(&self, shared: &Shared, event: impl FnOnce(TabId) -> UiEvent + 'static) {
        // The borrow ends before the offer.
        let routed = self.0.borrow_mut().route(event);
        if let Some(event) = routed {
            shared.outbox.emit(event);
        }
    }

    /// The view is being dropped (unloaded): its last signals reach no tab.
    pub(super) fn retire(&self) {
        let mut slot = self.0.borrow_mut();
        slot.retired = true;
        slot.waiting.clear();
    }

    /// Adoption: the view is `id`; what it said meanwhile goes out now.
    pub(super) fn bind(&self, id: TabId, shared: &Shared) {
        let events = self.0.borrow_mut().bind(id);
        for event in events {
            shared.outbox.emit(event);
        }
    }
}

/// `estimated-load-progress` (0.0..=1.0) as a percentage.
pub(super) fn percent(fraction: f64) -> u8 {
    if fraction.is_nan() {
        0
    } else {
        (fraction.clamp(0.0, 1.0) * 100.0).round() as u8
    }
}

/// A view's own settings (each view has its own, so JavaScript can be off
/// for one site's page and on for another's): WebKit's defaults, then the
/// program's `Configure`, then the inspector's developer extras once F12
/// turned them on.
pub(super) fn settings_for(shared: &Shared) -> webkit6::Settings {
    let settings = new_settings();
    if let Some(config) = shared.config.borrow().as_ref() {
        configure(&settings, config);
    }
    if shared.inspecting.get() {
        settings.set_enable_developer_extras(true);
    }
    settings
}

/// The view's own WebKit settings (not its GTK ones).
fn own_settings(view: &WebView) -> Option<webkit6::Settings> {
    WebViewExt::settings(view)
}

/// Every wired view (tabs and stashed children).
fn views(shared: &Shared) -> Vec<WebView> {
    shared.tags.borrow().keys().cloned().collect()
}

/// `Configure`: kept for the views made from now on, and applied to the
/// open ones.
pub(super) fn configure_all(shared: &Shared, config: &ViewConfig) {
    *shared.config.borrow_mut() = Some(config.clone());
    for view in views(shared) {
        if let Some(settings) = own_settings(&view) {
            configure(&settings, config);
            if shared.inspecting.get() {
                settings.set_enable_developer_extras(true);
            }
        }
    }
}

/// F12: developer extras on for every view, open and future.
pub(super) fn developer_extras_on(shared: &Shared) {
    shared.inspecting.set(true);
    for view in views(shared) {
        if let Some(settings) = own_settings(&view) {
            settings.set_enable_developer_extras(true);
        }
    }
}

/// The view's JavaScript, set for the site of `uri` (off when the program
/// listed it in `ScriptsOff`; a page with no site keeps it on).
pub(super) fn scripts_for(shared: &Shared, view: &WebView, uri: &str) {
    let on = crate::blocker::host_of(uri)
        .is_none_or(|host| !shared.scripts_off.borrow().contains(&host));
    if let Some(settings) = own_settings(view)
        && settings.enables_javascript() != on
    {
        settings.set_enable_javascript(on);
    }
}

/// `ScriptsOff`: the new set, and every view follows it for its page now.
pub(super) fn scripts_off(shared: &Shared, hosts: Vec<String>) {
    *shared.scripts_off.borrow_mut() = hosts.into_iter().collect();
    for view in views(shared) {
        let uri = text(view.uri());
        scripts_for(shared, &view, &uri);
    }
}

/// Before a navigation the user or the page asked for: the view's
/// JavaScript follows the target's site. `Other` navigations are skipped:
/// a frame's own load is one, and must not switch the page it is in (a
/// main-frame load of that kind is set when it starts, below, and the
/// browser's own loads in `load`).
fn scripts_before(
    shared: &Shared,
    view: &WebView,
    decision: &PolicyDecision,
    kind: PolicyDecisionType,
) {
    if kind != PolicyDecisionType::NavigationAction {
        return;
    }
    let Some(action) = decision
        .downcast_ref::<NavigationPolicyDecision>()
        .and_then(|d| d.navigation_action())
    else {
        return;
    };
    if action.navigation_type() != NavigationType::Other {
        let target = action.request().map(|r| text(r.uri())).unwrap_or_default();
        scripts_for(shared, view, &target);
    }
}

/// WebKit's defaults, with the browser named in the user agent.
pub(super) fn new_settings() -> webkit6::Settings {
    let settings = webkit6::Settings::new();
    // Appended to WebKit's own user agent, never a replacement for it.
    settings.set_user_agent_with_application_details(
        Some("vwebbrowser"),
        Some(env!("CARGO_PKG_VERSION")),
    );
    settings
}

/// Spell checking, on the default web context every view shares: enchant
/// checks text fields in the listed languages (a language with no installed
/// dictionary is skipped; the package wrapper adds its dictionaries to
/// XDG_DATA_DIRS).
pub(super) fn spelling(config: &ViewConfig) {
    let Some(context) = webkit6::WebContext::default() else {
        return;
    };
    let languages: Vec<&str> = config.spell_languages.iter().map(String::as_str).collect();
    context.set_spell_checking_languages(&languages);
    context.set_spell_checking_enabled(config.spell_check);
}

pub(super) fn configure(settings: &webkit6::Settings, config: &ViewConfig) {
    settings.set_hardware_acceleration_policy(if config.hardware_acceleration {
        HardwareAccelerationPolicy::Always
    } else {
        HardwareAccelerationPolicy::Never
    });
    settings.set_enable_developer_extras(config.developer_extras);
    settings.set_enable_back_forward_navigation_gestures(config.back_forward_gestures);
}

/// Ad and tracker blocking on the GTK side: the compiled content filters,
/// the tabs the program switched them off for, and the page loads that wait
/// while lists are still being loaded or compiled (so no page loads before
/// its filters, on the first start too).
#[derive(Default)]
pub(super) struct Blocking {
    filters: Vec<UserContentFilter>,
    off: HashSet<TabId>,
    waiting: usize,
    /// A load waiting for the lists: the view, its address, and the
    /// back/forward item to go to instead of loading it (a restore, #710).
    deferred: Vec<(WebView, String, Option<BackForwardListItem>)>,
}

impl Blocking {
    /// Whether the content filters are on for `tab` (they are by default).
    pub(super) fn is_on(&self, tab: TabId) -> bool {
        !self.off.contains(&tab)
    }

    pub(super) fn forget(&mut self, tab: TabId) {
        self.off.remove(&tab);
    }
}

/// Every filter on `manager`, or none.
fn filtered(manager: &UserContentManager, filters: &[UserContentFilter], on: bool) {
    manager.remove_all_filters();
    if on {
        for filter in filters {
            manager.add_filter(filter);
        }
    }
}

/// A new view's content manager, with the filters that are ready unless
/// blocking is off for `tab` (each view has its own, so blocking can be
/// switched per tab), and the injected scripts and styles (injection.rs).
/// None: a view not yet bound to a tab (blocking on).
pub(super) fn content_manager(shared: &Shared, tab: Option<TabId>) -> UserContentManager {
    let manager = UserContentManager::new();
    super::injection::apply(shared, &manager);
    let blocking = shared.blocking.borrow();
    filtered(
        &manager,
        &blocking.filters,
        tab.is_none_or(|t| blocking.is_on(t)),
    );
    manager
}

/// `view` loads `url`, now or, while filter lists are still loading, once
/// they all are.
/// A plain http address is loaded as https under HTTPS-only (HttpsUpgraded).
pub(super) fn load(shared: &Shared, view: &WebView, url: &str) {
    match internal::upgraded(shared, url) {
        Some(https) => {
            let tag = shared.tags.borrow().get(view).cloned();
            if let Some(tag) = tag {
                let from = url.to_string();
                tag.emit(shared, move |tab| UiEvent::HttpsUpgraded { tab, from });
            }
            load_as_is(shared, view, &https);
        }
        None => load_as_is(shared, view, url),
    }
}

/// `load`, with no HTTPS-only check (`url` is already the upgrade).
pub(super) fn load_as_is(shared: &Shared, view: &WebView, url: &str) {
    go(shared, view, url, None);
}

/// The browser's own load of `url`: by going to `item` (`url`'s entry in a
/// restored back/forward list), else by loading the address.
fn go(shared: &Shared, view: &WebView, url: &str, item: Option<BackForwardListItem>) {
    // The browser's own load: the gate lets an internal page through.
    let tag = shared.tags.borrow().get(view).cloned();
    if let Some(tag) = tag {
        tag.gate(|g| g.ask(url));
    }
    scripts_for(shared, view, url);
    let mut blocking = shared.blocking.borrow_mut();
    if blocking.waiting > 0 {
        blocking
            .deferred
            .push((view.clone(), url.to_string(), item));
    } else {
        drop(blocking);
        begin(view, url, item.as_ref());
    }
}

fn begin(view: &WebView, url: &str, item: Option<&BackForwardListItem>) {
    match item {
        Some(item) => view.go_to_back_forward_list_item(item),
        None => view.load_uri(url),
    }
}

/// The view's back/forward list, each page's scroll position and form
/// state, as WebKit serializes them (#710); None when it has none.
pub(super) fn captured(view: &WebView) -> Option<Vec<u8>> {
    view.session_state()?
        .serialize()
        .map(|bytes| bytes.to_vec())
}

/// SessionState for every adopted view (the last window is closing: the
/// program saves them with the session).
pub(super) fn capture_all(shared: &Shared) {
    let views: Vec<(WebView, TabId)> = shared
        .tags
        .borrow()
        .iter()
        .filter_map(|(view, tag)| tag.id().map(|id| (view.clone(), id)))
        .collect();
    for (view, tab) in views {
        if let Some(state) = captured(&view) {
            shared.outbox.emit(UiEvent::SessionState { tab, state });
        }
    }
}

/// RestoreState: `state` (a `captured` list) into the view, then its
/// current page, `url`, by going to that entry, so WebKit scrolls it back
/// to where it was. A current entry that is not `url` (the bytes were
/// captured before the last address change) keeps the list and loads `url`
/// after it. False when WebKit refused the bytes: `url` loads from scratch.
pub(super) fn restore(shared: &Shared, view: &WebView, url: &str, state: &[u8]) -> bool {
    let Some(session) = session_state(state) else {
        load(shared, view, url);
        return false;
    };
    view.restore_session_state(&session);
    let current = view
        .back_forward_list()
        .and_then(|list| list.current_item());
    match current {
        Some(item) if item.uri().as_deref() == Some(url) => go(shared, view, url, Some(item)),
        _ => load(shared, view, url),
    }
    true
}

/// The bytes as a WebKit session state; None for bytes WebKit cannot read.
fn session_state(state: &[u8]) -> Option<WebViewSessionState> {
    let bytes = glib::Bytes::from(state);
    // SAFETY: `bytes` is a valid GBytes for the call. The binding's
    // `WebViewSessionState::new` cannot express the NULL WebKit returns for
    // bytes it cannot decode, so the C call is made here and NULL checked;
    // a non-NULL result is a new reference, owned by the wrapper.
    unsafe {
        let raw = webkit6::ffi::webkit_web_view_session_state_new(
            glib::translate::ToGlibPtr::to_glib_none(&bytes).0,
        );
        if raw.is_null() {
            None
        } else {
            Some(glib::translate::from_glib_full(raw))
        }
    }
}

/// The program's `SetBlocking`: the tab's view uses the filters, or not,
/// from its next request on. The switch is kept for the tab even before its
/// view exists (the program sends it ahead of a load it starts), so the
/// view is made, and a deferred load starts, with it.
pub(super) fn set_blocking(shared: &Shared, view: Option<&WebView>, tab: TabId, on: bool) {
    let filters = {
        let mut blocking = shared.blocking.borrow_mut();
        if on {
            blocking.off.remove(&tab);
        } else {
            blocking.off.insert(tab);
        }
        blocking.filters.clone()
    };
    if let Some(manager) = view.and_then(|v| v.user_content_manager()) {
        filtered(&manager, &filters, on);
    }
}

/// Where compiled filters are kept: `$XDG_CACHE_HOME/vwebbrowser/filters`.
fn store_path() -> String {
    glib::user_cache_dir()
        .join("vwebbrowser")
        .join("filters")
        .to_string_lossy()
        .into_owned()
}

/// The program's `LoadFilters`: each list from the filter store, or, when
/// the store does not have that identifier, compiled from its JSON (and
/// stored). Each outcome is reported; page loads wait for the last one.
pub(super) fn load_filters(shared: &Rc<Shared>, lists: Vec<FilterList>) {
    if lists.is_empty() {
        return;
    }
    shared.blocking.borrow_mut().waiting += lists.len();
    let store = UserContentFilterStore::new(&store_path());
    prune(&store, lists.iter().map(|l| l.id.as_str()).collect());
    for list in lists {
        let (s, st, started) = (Rc::clone(shared), store.clone(), Instant::now());
        let FilterList { id, path } = list;
        let key = id.clone();
        store.load(
            &key,
            None::<&gio::Cancellable>,
            move |loaded| match loaded {
                Ok(filter) => finished(&s, id, Ok((filter, false)), started),
                Err(_) => {
                    let file = gio::File::for_path(&path);
                    let key = id.clone();
                    st.save_from_file(&key, &file, None::<&gio::Cancellable>, move |saved| {
                        let outcome = saved
                            .map(|filter| (filter, true))
                            .map_err(|e| format!("{path}: {}", e.message()));
                        finished(&s, id, outcome, started)
                    });
                }
            },
        );
    }
}

/// The store's file prefix (WebKit's `ContentRuleList-<identifier>`).
const STORED_PREFIX: &str = "ContentRuleList-";

/// Compiled lists the store keeps that are not in `keep` (an older list,
/// from before an update) are removed, so the cache does not grow with
/// every list update.
fn prune(store: &UserContentFilterStore, keep: HashSet<&str>) {
    let Ok(entries) = std::fs::read_dir(store_path()) else {
        return;
    };
    for entry in entries.flatten() {
        let name = entry.file_name().to_string_lossy().into_owned();
        if let Some(id) = name.strip_prefix(STORED_PREFIX)
            && !keep.contains(id)
        {
            store.remove(id, None::<&gio::Cancellable>, |_| {});
        }
    }
}

fn finished(
    shared: &Shared,
    id: String,
    outcome: Result<(UserContentFilter, bool), String>,
    started: Instant,
) {
    let millis = u64::try_from(started.elapsed().as_millis()).unwrap_or(u64::MAX);
    let event = match outcome {
        Ok((filter, compiled)) => {
            shared.blocking.borrow_mut().filters.push(filter);
            UiEvent::FilterReady {
                id,
                compiled,
                millis,
            }
        }
        Err(why) => UiEvent::FilterFailed { id, why },
    };
    shared.outbox.emit(event);
    let (filters, deferred, off) = {
        let mut blocking = shared.blocking.borrow_mut();
        blocking.waiting = blocking.waiting.saturating_sub(1);
        if blocking.waiting > 0 {
            return;
        }
        (
            blocking.filters.clone(),
            std::mem::take(&mut blocking.deferred),
            blocking.off.clone(),
        )
    };
    // The views made meanwhile have no filters yet; each gets them unless
    // the program switched blocking off for its tab (its site's switch,
    // sent before the load).
    for (view, url, item) in deferred {
        let tab = shared.tags.borrow().get(&view).and_then(|t| t.id());
        if let Some(manager) = view.user_content_manager() {
            filtered(&manager, &filters, tab.is_none_or(|t| !off.contains(&t)));
        }
        begin(&view, &url, item.as_ref());
    }
}

fn text(value: Option<glib::GString>) -> String {
    value.map(|v| v.to_string()).unwrap_or_default()
}

/// Every WebKit signal the program hears about, routed through `tag`.
pub(super) fn wire(view: &WebView, tag: &Tag, shared: &Rc<Shared>) {
    super::pagetools::wire(view, shared);
    super::webauthn::wire(view, tag, shared);
    let (t, s) = (tag.clone(), shared.clone());
    view.connect_title_notify(move |view| {
        let title = text(view.title());
        let s = homed(&t, &s);
        if t.id().is_some() && t.id() == s.selected.get() {
            s.title_window(&title);
        }
        t.emit(&s, move |id| UiEvent::TitleChanged(id, title));
    });

    let (t, s) = (tag.clone(), shared.clone());
    view.connect_uri_notify(move |view| {
        let uri = text(view.uri());
        t.emit(&s, move |id| UiEvent::UriChanged(id, uri));
    });

    let (t, s) = (tag.clone(), shared.clone());
    view.connect_load_changed(move |view, event| {
        let uri = text(view.uri());
        // The shim tokens issued for this navigation are this page's.
        if event == LoadEvent::Committed {
            super::webauthn::committed(&s, view, &uri);
        }
        // HTTPS-only, for the main frame (load-changed is its alone): a
        // plain http load that got past decide-policy (a script's, or a
        // frame-like `Other` navigation) is stopped before it commits and
        // loaded as https, once the signal has returned.
        if matches!(event, LoadEvent::Started | LoadEvent::Redirected)
            && let Some(https) = internal::upgraded(&s, &uri)
        {
            view.stop_loading();
            t.emit(&s, move |tab| UiEvent::HttpsUpgraded { tab, from: uri });
            let (s2, v) = (s.clone(), view.clone());
            glib::idle_add_local_once(move || load_as_is(&s2, &v, &https));
            return;
        }
        // The main frame's JavaScript follows its site as the load starts,
        // is redirected and commits (a frame's navigation may have set it).
        if matches!(
            event,
            LoadEvent::Started | LoadEvent::Redirected | LoadEvent::Committed
        ) {
            scripts_for(&s, view, &uri);
        }
        // A generated error page's own load is not reported: the tab stays
        // failed, and its machine knows the address to retry.
        match event {
            // Each guard asks the gate once; a hidden event falls to `_`.
            LoadEvent::Started if !t.gate(|g| g.started()) => {
                t.emit(&s, move |id| UiEvent::LoadStarted(id, uri))
            }
            LoadEvent::Redirected => t.emit(&s, move |id| UiEvent::LoadRedirected(id, uri)),
            LoadEvent::Committed if !t.gate(|g| g.committed(&uri)) => {
                // A new page: no reader button until Readability has seen it.
                if let Some(id) = t.id() {
                    super::reader::set(&s, id, false);
                }
                t.emit(&s, UiEvent::LoadCommitted)
            }
            LoadEvent::Finished if !t.gate(|g| g.finished()) => {
                t.emit(&s, UiEvent::LoadFinished);
                // The page's history as it is now, for unloading and the
                // saved session (#710).
                if let Some(state) = captured(view) {
                    t.emit(&s, move |tab| UiEvent::SessionState { tab, state });
                }
                super::reader::check(&t, &s, view, &uri);
            }
            _ => {}
        }
    });

    let (t, s) = (tag.clone(), shared.clone());
    view.connect_estimated_load_progress_notify(move |view| {
        if !t.gate(|g| g.generating()) {
            let p = percent(view.estimated_load_progress());
            t.emit(&s, move |id| UiEvent::Progress(id, p));
        }
    });

    let (t, s) = (tag.clone(), shared.clone());
    view.connect_load_failed(move |_, _, uri, error| failures::load_failed(&t, &s, uri, error));

    let (t, s) = (tag.clone(), shared.clone());
    view.connect_load_failed_with_tls_errors(move |_, uri, certificate, flags| {
        failures::tls_failed(&t, &s, uri, certificate, flags)
    });

    let (t, s) = (tag.clone(), shared.clone());
    view.connect_authenticate(move |_, request| failures::authenticate(&t, &s, request));

    let (t, s) = (tag.clone(), shared.clone());
    view.connect_web_process_terminated(move |_, _| t.emit(&s, UiEvent::WebProcessTerminated));

    // A tab playing audio is never unloaded.
    let (t, s) = (tag.clone(), shared.clone());
    view.connect_is_playing_audio_notify(move |view| {
        let playing = view.is_playing_audio();
        t.emit(&s, move |id| UiEvent::AudioChanged(id, playing));
    });

    let (t, s) = (tag.clone(), shared.clone());
    view.connect_close(move |_| t.emit(&s, UiEvent::PageClosed));

    // A beforeunload asking the user: WebKit's default dialog shows it (the
    // handler returns false), and the program stops waiting on the page.
    let (t, s) = (tag.clone(), shared.clone());
    view.connect_script_dialog(move |_, dialog| {
        if dialog.dialog_type() == webkit6::ScriptDialogType::BeforeUnloadConfirm {
            t.emit(&s, UiEvent::CloseAsked);
        }
        false
    });

    // Back and Forward follow the view's history. webkit6 0.6.1 does not
    // bind the list's `changed`, so it is connected by name.
    if let Some(list) = view.back_forward_list() {
        let (t, s) = (tag.clone(), shared.clone());
        list.connect_local("changed", false, move |values| {
            let list = values
                .first()
                .and_then(|v| v.get::<webkit6::BackForwardList>().ok());
            if let Some(list) = list {
                let (can_back, can_forward) =
                    (list.back_item().is_some(), list.forward_item().is_some());
                t.emit(&s, move |tab| UiEvent::HistoryState {
                    tab,
                    can_back,
                    can_forward,
                });
            }
            None
        });
    }

    // Every navigation passes the internal-pages gate (internal.rs).
    let (t, s) = (tag.clone(), shared.clone());
    view.connect_decide_policy(move |view, decision, kind| {
        // A middle-clicked link: a background child tab instead (#632).
        if let Some(uri) = super::linkmenu::middle_clicked(decision, kind) {
            decision.ignore();
            t.emit(&s, move |tab| UiEvent::OpenLinkRequested {
                tab,
                uri,
                target: LinkTarget::Child,
            });
            return true;
        }
        let handled = internal::decide(view, &t, &s, decision, kind);
        if handled {
            return true;
        }
        scripts_before(&s, view, decision, kind);
        // Documents made from here on get a shim token of their own.
        if kind == PolicyDecisionType::NavigationAction {
            super::webauthn::rotate(&s, view);
        }
        // A host's first page this session waits for its scriptlets.
        super::cosmetic::decide(&s, decision, kind)
    });
    shared.tags.borrow_mut().insert(view.clone(), tag.clone());

    // A link's context menu: our items above WebKit's own (#632).
    let (t, s) = (tag.clone(), shared.clone());
    view.connect_context_menu(move |_, menu, hit| {
        let link = hit
            .context_is_link()
            .then(|| hit.link_uri())
            .flatten()
            .map(|u| u.to_string());
        let home = homed(&t, &s);
        let entries =
            super::linkmenu::entries(link.as_deref(), &home.containers.borrow(), home.private);
        if let Some(uri) = link {
            let (t, s) = (t.clone(), Rc::clone(&s));
            let open: Rc<dyn Fn(LinkTarget)> = Rc::new(move |target| {
                let uri = uri.clone();
                t.emit(&s, move |tab| UiEvent::OpenLinkRequested {
                    tab,
                    uri,
                    target,
                });
            });
            super::linkmenu::prepend(menu, entries, &open);
        }
        false
    });

    // Camera, microphone, location, notifications, clipboard: held for the
    // program (permissions.rs); page notifications go to the desktop.
    let (t, s) = (tag.clone(), shared.clone());
    view.connect_permission_request(move |view, request| {
        super::permissions::request(&t, &homed(&t, &s), view, request)
    });
    let s = shared.clone();
    view.connect_show_notification(move |_, note| super::permissions::notify(&s, note));

    let (t, s) = (tag.clone(), shared.clone());
    view.connect_favicon_notify(move |view| {
        if let Some(id) = t.id() {
            s.home(id).rows.set_favicon(id, view.favicon());
        }
    });

    // A view made for `create` is shown once WebKit says it is ready; it
    // is the stack's visible child only when its tab is the selected one.
    let (t, s) = (tag.clone(), shared.clone());
    view.connect_ready_to_show(move |view| {
        view.set_visible(true);
        let s = homed(&t, &s);
        if t.id().is_some()
            && t.id() == s.selected.get()
            && let Some(w) = s.widgets.get()
        {
            w.stack.set_visible_child(view);
        }
    });

    // `target=_blank`, `window.open`: WebKit wants the new view now. It is
    // related to the opener (same web process and session), stashed under
    // a fresh nonce, and the program decides which tab it is.
    let (t, s) = (tag.clone(), shared.clone());
    view.connect_create(move |opener, action| {
        if let Some(id) = t.id() {
            s.related.borrow_mut().insert(id);
        }
        // Its own content manager (WebKit would share the opener's), so the
        // child's site decides its blocking.
        let child = WebView::builder()
            .related_view(opener)
            .user_content_manager(&content_manager(&s, None))
            .settings(&settings_for(&s))
            .visible(false)
            .hexpand(true)
            .vexpand(true)
            .build();
        let child_tag = Tag::default();
        wire(&child, &child_tag, &s);
        let nonce = s.next_nonce();
        s.stash
            .borrow_mut()
            .insert(nonce, (child.clone(), child_tag));
        let uri = action
            .request()
            .map(|request| text(request.uri()))
            .unwrap_or_default();
        t.emit(&s, move |parent| UiEvent::ChildRequested {
            parent,
            nonce,
            uri,
        });
        Some(child.upcast())
    });
}

/// The state of the window the view's tab is in now (a tab moves between
/// windows), else `s` (a view not yet adopted).
fn homed(t: &Tag, s: &Rc<Shared>) -> Rc<Shared> {
    t.id().map_or_else(|| Rc::clone(s), |id| s.home(id))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tab(id: u64) -> TabId {
        TabId { id }
    }

    #[test]
    fn a_bound_slot_routes_at_once() {
        let mut slot = Slot::bound(tab(3));
        assert_eq!(
            slot.route(UiEvent::LoadFinished),
            Some(UiEvent::LoadFinished(tab(3)))
        );
    }

    #[test]
    fn a_waiting_slot_replays_in_order_on_bind_then_routes_directly() {
        let mut slot = Slot::default();
        assert_eq!(slot.route(|id| UiEvent::LoadStarted(id, "a".into())), None);
        assert_eq!(slot.route(UiEvent::LoadCommitted), None);
        assert_eq!(slot.id(), None);
        assert_eq!(
            slot.bind(tab(7)),
            vec![
                UiEvent::LoadStarted(tab(7), "a".into()),
                UiEvent::LoadCommitted(tab(7))
            ]
        );
        assert_eq!(slot.id(), Some(tab(7)));
        assert!(slot.bind(tab(7)).is_empty());
        assert_eq!(
            slot.route(UiEvent::LoadFinished),
            Some(UiEvent::LoadFinished(tab(7)))
        );
    }

    #[test]
    fn a_waiting_slot_is_bounded() {
        let mut slot = Slot::default();
        for _ in 0..WAITING_CAP + 10 {
            slot.route(UiEvent::LoadFinished);
        }
        assert_eq!(slot.bind(tab(1)).len(), WAITING_CAP);
    }

    #[test]
    fn percent_rounds_and_clamps() {
        assert_eq!(percent(0.0), 0);
        assert_eq!(percent(0.404), 40);
        assert_eq!(percent(0.996), 100);
        assert_eq!(percent(1.5), 100);
        assert_eq!(percent(-1.0), 0);
        assert_eq!(percent(f64::NAN), 0);
    }

    #[test]
    fn a_web_page_cannot_open_an_internal_page_and_nothing_is_admitted() {
        let mut g = Gatekeeper::default();
        g.committed("https://site.test/");
        assert_eq!(g.decide("vwb:downloads", false), Gate::Refuse);
        assert!(!g.serve("vwb:downloads"));
        assert_eq!(
            g.decide("vwb-action:downloads/cancel?id=1", false),
            Gate::Refuse
        );
        // An ask for another page does not open this one, and is spent.
        g.ask("vwb:history");
        assert_eq!(g.decide("vwb:downloads", false), Gate::Refuse);
        assert_eq!(g.decide("vwb:history", false), Gate::Refuse);
    }

    #[test]
    fn the_browsers_ask_admits_one_request_for_that_page() {
        let mut g = Gatekeeper::default();
        g.ask("vwb:downloads");
        assert_eq!(g.decide("vwb:downloads", false), Gate::Load);
        assert!(!g.serve("vwb:history"));
        g.ask("vwb:downloads");
        assert_eq!(g.decide("vwb:downloads", false), Gate::Load);
        assert!(g.serve("vwb:Downloads"));
        assert!(!g.serve("vwb:downloads"), "an admission serves once");
        // A subresource (no navigation, so no admission) is never served.
        assert!(!g.serve("vwb:downloads"));
    }

    #[test]
    fn a_generated_error_page_may_run_its_own_actions_only() {
        let mut g = Gatekeeper::default();
        g.committed("https://site.test/");
        g.generate("https://bad.test/");
        assert!(g.started(), "the generated page's start is hidden");
        assert!(g.generating());
        assert!(g.committed("https://bad.test/"), "and its commit");
        assert!(g.finished(), "and its finish");
        assert!(!g.generating());
        assert_eq!(g.decide("vwb-action:error/proceed", false), Gate::Act);
        assert_eq!(g.decide("vwb-action:error/retry", false), Gate::Act);
        assert_eq!(
            g.decide("vwb-action:downloads/remove?id=1", false),
            Gate::Refuse
        );
        assert_eq!(g.decide("vwb:downloads", false), Gate::Refuse);
        // The next page is judged by its own address again.
        assert!(!g.started());
        assert!(!g.committed("https://bad.test/"));
        assert_eq!(g.decide("vwb-action:error/proceed", false), Gate::Refuse);
    }

    #[test]
    fn a_web_page_can_never_run_proceed() {
        // Committed as a web page: refused, and asking does not help.
        let mut g = Gatekeeper::default();
        g.committed("https://evil.test/");
        assert_eq!(g.decide("vwb-action:error/proceed", false), Gate::Refuse);
        g.ask("vwb-action:error/proceed");
        assert_eq!(g.decide("vwb-action:error/proceed", false), Gate::Refuse);
        // A web page that commits in place of the generated one (another
        // address, or another load started after it) is not trusted.
        g.generate("https://bad.test/");
        assert!(!g.committed("https://evil.test/"));
        assert_eq!(g.decide("vwb-action:error/proceed", false), Gate::Refuse);
        g.generate("https://bad.test/");
        assert!(g.started());
        assert!(!g.started(), "a second load supersedes the generated one");
        assert!(!g.committed("https://bad.test/"));
        assert_eq!(g.decide("vwb-action:error/proceed", false), Gate::Refuse);
    }

    #[test]
    fn an_internal_page_may_navigate_and_act_until_a_web_page_commits() {
        let mut g = Gatekeeper::default();
        g.committed("vwb:downloads");
        assert_eq!(g.decide("vwb:downloads", false), Gate::Load);
        assert_eq!(
            g.decide("vwb-action:downloads/cancel?id=1", false),
            Gate::Act
        );
        assert_eq!(g.decide("https://site.test/", false), Gate::Pass);
        g.committed("https://site.test/");
        assert_eq!(
            g.decide("vwb-action:downloads/cancel?id=1", false),
            Gate::Refuse
        );
        // Back or forward in the tab's own history is the user's.
        assert_eq!(g.decide("vwb:downloads", true), Gate::Load);
    }
}
