//! One web view's wiring: WebKit's signals become `UiEvent`s.
//!
//! Handlers reach the effect world through the [`Outbox`](super::Outbox) and
//! read the edge's [`Shared`] state, never the registry: a WebKit call made
//! while a command is being applied may emit a signal synchronously.

use std::cell::RefCell;
use std::rc::Rc;

use gtk::glib;
use gtk4 as gtk;
use webkit6::prelude::*;
use webkit6::{HardwareAccelerationPolicy, LoadEvent, WebView};

use super::Shared;
use crate::ui::{TabId, UiEvent, ViewConfig};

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
}

impl Slot {
    pub(super) fn bound(id: TabId) -> Self {
        Slot {
            id: Some(id),
            waiting: Vec::new(),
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

    fn emit(&self, shared: &Shared, event: impl FnOnce(TabId) -> UiEvent + 'static) {
        // The borrow ends before the offer.
        let routed = self.0.borrow_mut().route(event);
        if let Some(event) = routed {
            shared.outbox.emit(event);
        }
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

/// The settings every view is built with (one object, shared, so a
/// `Configure` reaches the open views and the future ones alike).
pub(super) fn new_settings() -> webkit6::Settings {
    let settings = webkit6::Settings::new();
    // Appended to WebKit's own user agent, never a replacement for it.
    settings.set_user_agent_with_application_details(
        Some("vwebbrowser"),
        Some(env!("CARGO_PKG_VERSION")),
    );
    settings
}

pub(super) fn configure(settings: &webkit6::Settings, config: &ViewConfig) {
    settings.set_hardware_acceleration_policy(if config.hardware_acceleration {
        HardwareAccelerationPolicy::Always
    } else {
        HardwareAccelerationPolicy::Never
    });
    settings.set_enable_developer_extras(config.developer_extras);
}

fn text(value: Option<glib::GString>) -> String {
    value.map(|v| v.to_string()).unwrap_or_default()
}

/// Every WebKit signal the program hears about, routed through `tag`.
pub(super) fn wire(view: &WebView, tag: &Tag, shared: &Rc<Shared>) {
    let (t, s) = (tag.clone(), shared.clone());
    view.connect_title_notify(move |view| {
        let title = text(view.title());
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
        match event {
            LoadEvent::Started => t.emit(&s, move |id| UiEvent::LoadStarted(id, uri)),
            LoadEvent::Redirected => t.emit(&s, move |id| UiEvent::LoadRedirected(id, uri)),
            LoadEvent::Committed => t.emit(&s, UiEvent::LoadCommitted),
            LoadEvent::Finished => t.emit(&s, UiEvent::LoadFinished),
            _ => {}
        }
    });

    let (t, s) = (tag.clone(), shared.clone());
    view.connect_estimated_load_progress_notify(move |view| {
        let p = percent(view.estimated_load_progress());
        t.emit(&s, move |id| UiEvent::Progress(id, p));
    });

    let (t, s) = (tag.clone(), shared.clone());
    view.connect_load_failed(move |_, _, uri, error| {
        // A load superseded by another (a click mid-load, Stop) is not a
        // failure of the page.
        if !error.matches(webkit6::NetworkError::Cancelled) {
            let why = format!("{uri}: {}", error.message());
            t.emit(&s, move |id| UiEvent::LoadFailed(id, why));
        }
        // WebKit's own error page still shows.
        false
    });

    let (t, s) = (tag.clone(), shared.clone());
    view.connect_load_failed_with_tls_errors(move |_, _, _, _| {
        t.emit(&s, UiEvent::TlsError);
        false
    });

    let (t, s) = (tag.clone(), shared.clone());
    view.connect_web_process_terminated(move |_, _| t.emit(&s, UiEvent::WebProcessTerminated));

    let (t, s) = (tag.clone(), shared.clone());
    view.connect_close(move |_| t.emit(&s, UiEvent::PageClosed));

    let (t, s) = (tag.clone(), shared.clone());
    view.connect_favicon_notify(move |view| {
        if let Some(id) = t.id() {
            s.rows.set_favicon(id, view.favicon());
        }
    });

    // A view made for `create` is shown once WebKit says it is ready; it
    // is the stack's visible child only when its tab is the selected one.
    let (t, s) = (tag.clone(), shared.clone());
    view.connect_ready_to_show(move |view| {
        view.set_visible(true);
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
        let child = WebView::builder()
            .related_view(opener)
            .settings(s.settings())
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
}
