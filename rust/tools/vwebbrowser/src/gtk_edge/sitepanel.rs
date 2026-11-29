//! The per-site panel's widgets (src/sitepanel.vlt decides what it shows):
//! the site-info button left of the address bar, whose icon follows the
//! selected tab's address, and its popover with the connection, the site's
//! switches, the global third-party cookie rule, the remembered
//! permissions (each with Revoke) and "Clear site data". Every control is
//! reported for the tab the panel was shown for; the program stores it and
//! answers (a page with no site gets its panel back, unchanged).
//!
//! Also here: the session's cookie policy and clearing a site's data in
//! WebKit's website data manager.

use std::cell::{Cell, RefCell};
use std::rc::Rc;

use gtk::glib;
use gtk4 as gtk;
use webkit6::prelude::*;
use webkit6::{
    CookieAcceptPolicy, NetworkSession, WebsiteData, WebsiteDataManager, WebsiteDataTypes,
};

use super::Shared;
use crate::ui::{SitePanel, TabId, UiEvent};

/// The button's icon and tooltip, by how the page is connected:
/// `overridden` when its site's certificate was accepted with Proceed.
fn icon_of(uri: &str, overridden: bool) -> (&'static str, &'static str) {
    if uri.starts_with("https://") && overridden {
        (
            "channel-insecure-symbolic",
            "Site settings: not secure, certificate accepted manually (Ctrl+I)",
        )
    } else if uri.starts_with("https://") {
        (
            "channel-secure-symbolic",
            "Site settings: encrypted connection (Ctrl+I)",
        )
    } else if uri.starts_with("http://") {
        (
            "channel-insecure-symbolic",
            "Site settings: not encrypted (Ctrl+I)",
        )
    } else {
        ("dialog-information-symbolic", "Page information (Ctrl+I)")
    }
}

/// The site-info button, its popover, and the panel's blocking switch
/// while it is shown (the shield and SetBlocking keep it in step).
pub(super) struct Panel {
    button: gtk::Button,
    popover: gtk::Popover,
    tab: Cell<Option<TabId>>,
    blocking: RefCell<Option<gtk::Switch>>,
    /// Set while the edge itself sets a switch, so it is not the user's.
    sync: Rc<Cell<bool>>,
}

impl Panel {
    pub(super) fn build(shared: &Rc<Shared>) -> Self {
        let (icon, tip) = icon_of("", false);
        let button = gtk::Button::from_icon_name(icon);
        button.set_tooltip_text(Some(tip));
        let popover = gtk::Popover::new();
        popover.set_parent(&button);
        let s = Rc::clone(shared);
        button.connect_clicked(move |_| s.emit_for_selected(UiEvent::SitePanelRequested));
        Self {
            button,
            popover,
            tab: Cell::new(None),
            blocking: RefCell::new(None),
            sync: Rc::new(Cell::new(false)),
        }
    }

    pub(super) fn button(&self) -> &gtk::Button {
        &self.button
    }

    /// The icon for the selected tab's address.
    pub(super) fn icon_for(&self, shared: &Shared, uri: &str) {
        let host = crate::privacy::host_of(uri);
        let overridden = shared.overridden.borrow().contains(&host);
        let (icon, tip) = icon_of(uri, overridden);
        self.button.set_icon_name(icon);
        self.button.set_tooltip_text(Some(tip));
    }

    /// Another tab is selected: its panel is not this one.
    pub(super) fn close(&self) {
        self.popover.popdown();
    }

    /// SetBlocking for `tab`: the open panel's switch follows.
    pub(super) fn blocking_set(&self, tab: TabId, on: bool) {
        if self.tab.get() != Some(tab) || !self.popover.is_visible() {
            return;
        }
        if let Some(switch) = self.blocking.borrow().as_ref() {
            self.sync.set(true);
            switch.set_active(on);
            self.sync.set(false);
        }
    }

    /// ShowSitePanel for the selected `tab`: the popover, rebuilt and shown.
    /// The keyboard starts on its first switch.
    pub(super) fn show(&self, shared: &Rc<Shared>, tab: TabId, panel: &SitePanel) {
        let site = panel.host.is_some();
        let body = gtk::Box::new(gtk::Orientation::Vertical, 8);
        body.set_margin_top(8);
        body.set_margin_bottom(8);
        body.set_margin_start(8);
        body.set_margin_end(8);
        body.set_width_request(320);
        let title = gtk::Label::new(Some(panel.host.as_deref().unwrap_or("This page")));
        title.add_css_class("heading");
        title.set_xalign(0.0);
        body.append(&title);
        body.append(&wrapped(&panel.connection));

        let switch_row = |label: &str, on: bool, event: fn(TabId, bool) -> UiEvent| {
            let row = gtk::Box::new(gtk::Orientation::Horizontal, 8);
            let text = gtk::Label::new(Some(label));
            text.set_hexpand(true);
            text.set_xalign(0.0);
            let switch = gtk::Switch::builder()
                .active(on)
                .sensitive(site)
                .valign(gtk::Align::Center)
                .build();
            switch.update_property(&[gtk::accessible::Property::Label(label)]);
            let (s, sync) = (Rc::clone(shared), Rc::clone(&self.sync));
            switch.connect_active_notify(move |sw| {
                if !sync.get() {
                    s.outbox.emit(event(tab, sw.is_active()));
                }
            });
            row.append(&text);
            row.append(&switch);
            body.append(&row);
            switch
        };
        let scripts = switch_row("JavaScript", panel.javascript, UiEvent::JavascriptToggled);
        let blocking = switch_row(
            "Block ads and trackers",
            panel.blocking,
            UiEvent::BlockingToggled,
        );
        switch_row(
            "Keep me logged in",
            panel.keep_logged_in,
            UiEvent::KeepLoggedInToggled,
        );
        switch_row(
            "Force dark mode",
            panel.force_dark,
            UiEvent::ForceDarkToggled,
        );
        body.append(&wrapped(&panel.cookies));

        // Right after the switches, so the keyboard reaches it in the same
        // number of steps whatever the permissions list holds.
        let clear = gtk::Button::with_label("Clear site data");
        clear.set_sensitive(site);
        clear.set_tooltip_text(Some("Cookies, storage and caches of this site"));
        let s = Rc::clone(shared);
        clear.connect_clicked(move |_| s.outbox.emit(UiEvent::SiteDataClearRequested(tab)));
        body.append(&clear);

        let heading = gtk::Label::new(Some("Permissions"));
        heading.add_css_class("heading");
        heading.set_xalign(0.0);
        body.append(&heading);
        if panel.permissions.is_empty() {
            body.append(&wrapped("None remembered"));
        }
        for permission in &panel.permissions {
            let row = gtk::Box::new(gtk::Orientation::Horizontal, 8);
            let text = gtk::Label::new(Some(&permission.label));
            text.set_hexpand(true);
            text.set_xalign(0.0);
            let revoke = gtk::Button::with_label("Revoke");
            let (s, kind) = (Rc::clone(shared), permission.kind);
            revoke.connect_clicked(move |_| s.outbox.emit(UiEvent::PermissionRevoked(tab, kind)));
            row.append(&text);
            row.append(&revoke);
            body.append(&row);
        }

        self.tab.set(Some(tab));
        *self.blocking.borrow_mut() = Some(blocking);
        let refresh = self.popover.is_visible();
        self.popover.set_child(Some(&body));
        if !refresh {
            self.popover.popup();
            if site {
                scripts.grab_focus();
            }
        }
    }
}

fn wrapped(text: &str) -> gtk::Label {
    let label = gtk::Label::new(Some(text));
    label.set_wrap(true);
    label.set_xalign(0.0);
    label.set_max_width_chars(40);
    label
}

/// The session's third-party cookie rule (every site alike). Intelligent
/// Tracking Prevention is on in every session (gtk_edge::persistent_session).
pub(super) fn cookie_policy(session: &NetworkSession, block_third_party: bool) {
    if let Some(cookies) = session.cookie_manager() {
        cookies.set_accept_policy(if block_third_party {
            CookieAcceptPolicy::NoThirdParty
        } else {
            CookieAcceptPolicy::Always
        });
    }
}

/// Whether WebKit's record `name` (a registrable domain, or a host) belongs
/// to the site `host`: the same name, or `host` is under it.
fn belongs(host: &str, name: &str) -> bool {
    let (host, name) = (host.to_ascii_lowercase(), name.to_ascii_lowercase());
    !name.is_empty() && (host == name || host.ends_with(&format!(".{name}")))
}

/// ClearSiteData: every kind of data WebKit keeps for `host` (cookies,
/// storage, caches), removed; answered with SiteDataCleared.
pub(super) fn clear(shared: &Rc<Shared>, session: &NetworkSession, host: String) {
    let Some(manager) = session.website_data_manager() else {
        shared.outbox.emit(UiEvent::SiteDataCleared {
            host,
            removed: 0,
            error: Some("the session keeps no website data".to_string()),
        });
        return;
    };
    let s = Rc::clone(shared);
    let m = manager.clone();
    manager.fetch(
        WebsiteDataTypes::ALL,
        None::<&gtk::gio::Cancellable>,
        move |fetched| {
            let records = match fetched {
                Ok(all) => all
                    .into_iter()
                    .filter(|d| d.name().is_some_and(|n| belongs(&host, &n)))
                    .collect::<Vec<_>>(),
                Err(e) => {
                    s.outbox.emit(UiEvent::SiteDataCleared {
                        host,
                        removed: 0,
                        error: Some(e.to_string()),
                    });
                    return;
                }
            };
            let removed = records.len();
            if removed == 0 {
                s.outbox.emit(UiEvent::SiteDataCleared {
                    host,
                    removed,
                    error: None,
                });
                return;
            }
            remove(&m, &records, move |result| {
                s.outbox.emit(UiEvent::SiteDataCleared {
                    host,
                    removed,
                    error: result.err().map(|e| e.to_string()),
                })
            });
        },
    );
}

/// ClearOnExit: every kind of data WebKit keeps (cookies, storage, caches,
/// HSTS) for every site except the `keep` hosts (a record stays when a kept
/// host belongs to it); answered with ExitDataCleared. History and
/// bookmarks are the program's own store, which WebKit never sees.
///
/// Every session at once (Default, each container's): one ExitDataCleared
/// with the sums over them and the first error, once all have answered.
pub(super) fn clear_except(shared: &Rc<Shared>, sessions: Vec<NetworkSession>, keep: Vec<String>) {
    struct Tally {
        left: usize,
        removed: usize,
        kept: usize,
        error: Option<String>,
    }
    if sessions.is_empty() {
        shared.outbox.emit(UiEvent::ExitDataCleared {
            removed: 0,
            kept: 0,
            error: None,
        });
        return;
    }
    let tally = Rc::new(RefCell::new(Tally {
        left: sessions.len(),
        removed: 0,
        kept: 0,
        error: None,
    }));
    for session in sessions {
        let (s, t) = (Rc::clone(shared), Rc::clone(&tally));
        cleared_except(&session, keep.clone(), move |removed, kept, error| {
            let mut t = t.borrow_mut();
            t.left -= 1;
            t.removed += removed;
            t.kept += kept;
            if t.error.is_none() {
                t.error = error;
            }
            if t.left == 0 {
                s.outbox.emit(UiEvent::ExitDataCleared {
                    removed: t.removed,
                    kept: t.kept,
                    error: t.error.take(),
                });
            }
        });
    }
}

/// One session's part of ClearOnExit: `done` with how many records went,
/// how many stayed, and the error if any.
fn cleared_except(
    session: &NetworkSession,
    keep: Vec<String>,
    done: impl FnOnce(usize, usize, Option<String>) + 'static,
) {
    let Some(manager) = session.website_data_manager() else {
        done(0, 0, Some("the session keeps no website data".to_string()));
        return;
    };
    let m = manager.clone();
    manager.fetch(
        WebsiteDataTypes::ALL,
        None::<&gtk::gio::Cancellable>,
        move |fetched| {
            let all = match fetched {
                Ok(all) => all,
                Err(e) => return done(0, 0, Some(e.to_string())),
            };
            let (kept, gone): (Vec<_>, Vec<_>) = all.into_iter().partition(|d| {
                d.name()
                    .is_some_and(|n| keep.iter().any(|host| belongs(host, &n)))
            });
            let (removed, kept) = (gone.len(), kept.len());
            if removed == 0 {
                return done(removed, kept, None);
            }
            remove(&m, &gone, move |result| {
                done(removed, kept, result.err().map(|e| e.to_string()))
            });
        },
    );
}

type Removed = Box<dyn FnOnce(Result<(), glib::Error>)>;

/// webkit_website_data_manager_remove, which webkit6 0.6 does not bind
/// (its GList argument): `records` (every type of each) removed, then `done`.
fn remove(
    manager: &WebsiteDataManager,
    records: &[WebsiteData],
    done: impl FnOnce(Result<(), glib::Error>) + 'static,
) {
    use glib::translate::{IntoGlib, ToGlibPtr, from_glib_full};

    unsafe extern "C" fn finished(
        source: *mut glib::gobject_ffi::GObject,
        result: *mut gtk::gio::ffi::GAsyncResult,
        data: glib::ffi::gpointer,
    ) {
        // SAFETY: `data` is the Box leaked below, given to this callback
        // once; `source` is the manager the call was made on.
        unsafe {
            let done = Box::from_raw(data as *mut Removed);
            let mut error = std::ptr::null_mut();
            let ok = webkit6::ffi::webkit_website_data_manager_remove_finish(
                source as *mut _,
                result,
                &mut error,
            );
            done(if ok == glib::ffi::GFALSE {
                Err(from_glib_full(error))
            } else {
                Ok(())
            });
        }
    }

    let done: Removed = Box::new(done);
    let data = Box::into_raw(Box::new(done)) as glib::ffi::gpointer;
    // SAFETY: the list borrows the records' pointers, which `records` keeps
    // alive for the call; WebKit copies the list before it returns (transfer
    // none), so it is freed (not its elements) right after. The callback
    // runs once, on this thread's main context.
    unsafe {
        let mut list: *mut glib::ffi::GList = std::ptr::null_mut();
        for record in records.iter().rev() {
            let ptr: *mut webkit6::ffi::WebKitWebsiteData = record.to_glib_none().0;
            list = glib::ffi::g_list_prepend(list, ptr as glib::ffi::gpointer);
        }
        webkit6::ffi::webkit_website_data_manager_remove(
            manager.to_glib_none().0,
            WebsiteDataTypes::ALL.into_glib(),
            list,
            std::ptr::null_mut(),
            Some(finished),
            data,
        );
        glib::ffi::g_list_free(list);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_record_belongs_to_its_site_and_the_sites_under_it_only() {
        assert!(belongs("site.test", "site.test"));
        assert!(belongs("www.Site.test", "site.test"));
        assert!(!belongs("site.test", "www.site.test"));
        assert!(!belongs("othersite.test", "site.test"));
        assert!(!belongs("site.test", ""));
    }

    #[test]
    fn the_icon_follows_the_connection() {
        assert_eq!(
            icon_of("https://site.test/", false).0,
            "channel-secure-symbolic"
        );
        assert_eq!(
            icon_of("https://site.test/", true).0,
            "channel-insecure-symbolic"
        );
        assert_eq!(
            icon_of("http://site.test/", false).0,
            "channel-insecure-symbolic"
        );
        assert_eq!(
            icon_of("vwb:history", false).0,
            "dialog-information-symbolic"
        );
    }
}
