//! Permission requests (src/permissions.vlt decides them).
//!
//! WebKit's `permission-request` is held here under a nonce until the
//! program's `ResolvePermission`; the program either answers at once (a
//! remembered answer) or asks for the inline bar (`AskPermission`). The bar
//! sits between the toolbar and the view and shows the selected tab's oldest
//! waiting request: Allow (Alt+A), Deny (Alt+D), "Remember for this site"
//! (Alt+R). Subtypes the browser never grants (device info, media keys,
//! pointer lock, website data access, XR) are denied here, unasked.
//!
//! Page notifications (`show-notification`) go to the desktop as
//! `gio::Notification`s.

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::rc::Rc;

use gtk::gio;
use gtk4 as gtk;
use webkit6::prelude::*;
use webkit6::{
    ClipboardPermissionRequest, GeolocationPermissionRequest, NotificationPermissionRequest,
    PermissionRequest, UserMediaPermissionRequest, WebView,
};

use super::Shared;
use super::view::Tag;
use crate::ui::{PermissionKind, TabId, UiEvent};

/// The requests waiting for the program, and the asks the bar shows.
#[derive(Default)]
pub(super) struct Pending {
    requests: RefCell<HashMap<u64, PermissionRequest>>,
    /// Per tab, the asks waiting for the bar, oldest first: (nonce, message).
    asks: RefCell<HashMap<TabId, Vec<(u64, String)>>>,
    /// The ask the bar shows now.
    shown: Cell<Option<(TabId, u64)>>,
}

/// The inline bar.
pub(super) struct Bar {
    revealer: gtk::Revealer,
    label: gtk::Label,
    remember: gtk::CheckButton,
}

impl Bar {
    pub(super) fn build(shared: &Rc<Shared>) -> Bar {
        let label = gtk::Label::builder()
            .hexpand(true)
            .xalign(0.0)
            .wrap(true)
            .build();
        // No mnemonics: Alt+A / Alt+D / Alt+R are the keymap's alone
        // (src/keymap.vlt); with both, a quick Alt+A after Alt+R was missed.
        let remember = gtk::CheckButton::with_label("Remember for this site");
        remember.set_tooltip_text(Some("Alt+R"));
        let deny = gtk::Button::with_label("Deny");
        deny.set_tooltip_text(Some("Alt+D"));
        let allow = gtk::Button::with_label("Allow");
        allow.set_tooltip_text(Some("Alt+A"));
        allow.add_css_class("suggested-action");
        let row = gtk::Box::new(gtk::Orientation::Horizontal, 8);
        row.set_margin_start(8);
        row.set_margin_end(8);
        row.set_margin_top(4);
        row.set_margin_bottom(4);
        row.append(&gtk::Image::from_icon_name("dialog-question-symbolic"));
        row.append(&label);
        row.append(&remember);
        row.append(&deny);
        row.append(&allow);
        let revealer = gtk::Revealer::builder()
            .transition_type(gtk::RevealerTransitionType::SlideDown)
            .reveal_child(false)
            .child(&row)
            .build();
        let s = Rc::clone(shared);
        allow.connect_clicked(move |_| {
            answer(&s, true);
        });
        let s = Rc::clone(shared);
        deny.connect_clicked(move |_| {
            answer(&s, false);
        });
        Bar {
            revealer,
            label,
            remember,
        }
    }

    pub(super) fn widget(&self) -> &gtk::Revealer {
        &self.revealer
    }
}

/// What the program is asked about for `request`; None for a subtype the
/// browser never grants.
fn kinds_of(request: &PermissionRequest) -> Option<Vec<PermissionKind>> {
    if let Some(media) = request.downcast_ref::<UserMediaPermissionRequest>() {
        let mut kinds = Vec::new();
        if media.is_for_video_device() {
            kinds.push(PermissionKind::Camera);
        }
        if media.is_for_audio_device() {
            kinds.push(PermissionKind::Microphone);
        }
        return (!kinds.is_empty()).then_some(kinds);
    }
    if request.is::<GeolocationPermissionRequest>() {
        Some(vec![PermissionKind::Location])
    } else if request.is::<NotificationPermissionRequest>() {
        Some(vec![PermissionKind::Notifications])
    } else if request.is::<ClipboardPermissionRequest>() {
        Some(vec![PermissionKind::Clipboard])
    } else {
        None
    }
}

/// `permission-request`: held for the program (true keeps it pending), or
/// denied at once for a subtype the browser never grants.
pub(super) fn request(
    tag: &Tag,
    shared: &Shared,
    view: &WebView,
    request: &PermissionRequest,
) -> bool {
    let Some(kinds) = kinds_of(request) else {
        request.deny();
        return true;
    };
    let nonce = shared.next_nonce();
    shared
        .permissions
        .requests
        .borrow_mut()
        .insert(nonce, request.clone());
    let uri = view.uri().map(|u| u.to_string()).unwrap_or_default();
    tag.emit(shared, move |tab| UiEvent::PermissionRequested {
        tab,
        nonce,
        uri,
        kinds,
    });
    true
}

/// `ResolvePermission`: the request is answered and leaves the bar.
pub(super) fn resolve(shared: &Shared, nonce: u64, allow: bool) {
    let held = shared.permissions.requests.borrow_mut().remove(&nonce);
    match held {
        Some(request) if allow => request.allow(),
        Some(request) => request.deny(),
        None => eprintln!("vwebbrowser: no permission request {nonce} is held"),
    }
    let tab = {
        let mut asks = shared.permissions.asks.borrow_mut();
        let tab = asks
            .iter()
            .find(|(_, list)| list.iter().any(|(n, _)| *n == nonce))
            .map(|(tab, _)| *tab);
        if let Some(list) = tab.and_then(|t| asks.get_mut(&t)) {
            list.retain(|(n, _)| *n != nonce);
        }
        tab
    };
    if let Some(tab) = tab
        && shared.selected.get() == Some(tab)
    {
        show_for(shared, tab);
    }
}

/// `AskPermission`: the ask waits in its tab, shown while it is selected.
pub(super) fn ask(shared: &Shared, tab: TabId, nonce: u64, message: String) {
    if !shared.permissions.requests.borrow().contains_key(&nonce) {
        return;
    }
    shared
        .permissions
        .asks
        .borrow_mut()
        .entry(tab)
        .or_default()
        .push((nonce, message));
    if shared.selected.get() == Some(tab) {
        show_for(shared, tab);
    }
}

/// The bar for `tab` (selected): its oldest waiting ask, else hidden.
pub(super) fn show_for(shared: &Shared, tab: TabId) {
    let Some(w) = shared.widgets.get() else {
        return;
    };
    let first = shared
        .permissions
        .asks
        .borrow()
        .get(&tab)
        .and_then(|list| list.first().cloned());
    let bar = &w.permission_bar;
    match first {
        Some((nonce, message)) => {
            if shared.permissions.shown.get() != Some((tab, nonce)) {
                bar.remember.set_active(false);
            }
            bar.label.set_text(&message);
            shared.permissions.shown.set(Some((tab, nonce)));
            bar.revealer.set_reveal_child(true);
        }
        None => {
            shared.permissions.shown.set(None);
            bar.revealer.set_reveal_child(false);
        }
    }
}

/// `CloseTab`: its asks leave the bar (the program resolved them first).
pub(super) fn forget(shared: &Shared, tab: TabId) {
    shared.permissions.asks.borrow_mut().remove(&tab);
    if shared
        .permissions
        .shown
        .get()
        .is_some_and(|(t, _)| t == tab)
    {
        show_for(shared, tab);
    }
}

/// Allow / Deny on the bar (or Alt+A / Alt+D): the answer goes to the
/// program, the bar moves on. False when the bar shows nothing.
pub(super) fn answer(shared: &Shared, allow: bool) -> bool {
    let Some((tab, nonce)) = shared.permissions.shown.get() else {
        return false;
    };
    let Some(w) = shared.widgets.get() else {
        return false;
    };
    let remember = w.permission_bar.remember.is_active();
    if let Some(list) = shared.permissions.asks.borrow_mut().get_mut(&tab) {
        list.retain(|(n, _)| *n != nonce);
    }
    shared.outbox.emit(UiEvent::PermissionAnswered {
        tab,
        nonce,
        allow,
        remember,
    });
    show_for(shared, tab);
    true
}

/// Alt+R: flips "Remember for this site". False when the bar shows nothing.
pub(super) fn toggle_remember(shared: &Shared) -> bool {
    let (Some(_), Some(w)) = (shared.permissions.shown.get(), shared.widgets.get()) else {
        return false;
    };
    let remember = &w.permission_bar.remember;
    remember.set_active(!remember.is_active());
    true
}

/// `show-notification`: the page's notification on the desktop. When the
/// application is not on the session bus, WebKit's own handling applies.
pub(super) fn notify(shared: &Shared, note: &webkit6::Notification) -> bool {
    let Some(app) = shared.widgets.get().and_then(|w| w.window.application()) else {
        return false;
    };
    if !app.is_registered() {
        eprintln!(
            "vwebbrowser: not registered on the session bus; a page notification is left to WebKit"
        );
        return false;
    }
    let title = note.title().map(|t| t.to_string()).unwrap_or_default();
    let shown = gio::Notification::new(&title);
    if let Some(body) = note.body() {
        shown.set_body(Some(&body));
    }
    let id = format!("web-{}", note.id());
    app.send_notification(Some(&id), &shown);
    note.connect_closed(move |_| app.withdraw_notification(&id));
    true
}
