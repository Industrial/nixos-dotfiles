//! Page tools that stay in the window: the find bar (Ctrl+F, F3,
//! Shift+F3), printing (Ctrl+P), fullscreen (F11, and a page's own HTML5
//! fullscreen) and the inspector (F12). None of them changes anything the
//! program keeps. Zoom and view source go through the program
//! (`pagetools.vlt`); the edge applies `SetZoom` and answers `FetchSource`.

use std::cell::Cell;
use std::rc::Rc;

use gtk::glib;
use gtk4 as gtk;
use webkit6::prelude::*;
use webkit6::{FindOptions, PrintOperation, WebView};

use super::{Shared, visible_view};
use crate::ui::UiEvent;

/// How many matches the find bar counts before it says "1000+".
const MAX_MATCHES: u32 = 1000;

/// The find bar's label for `count` matches of a non-empty query.
pub(super) fn match_label(count: u32) -> String {
    match count {
        0 => "No matches".to_owned(),
        1 => "1 match".to_owned(),
        n if n >= MAX_MATCHES => format!("{MAX_MATCHES}+ matches"),
        n => format!("{n} matches"),
    }
}

/// What a key that leaves fullscreen does, given whether the window is
/// fullscreen and whether a page holds HTML5 fullscreen.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum Leave {
    /// Ask the page to leave its fullscreen; its `leave-fullscreen` then
    /// restores the window.
    Page,
    /// Restore the window and its toolbar and sidebar.
    Window,
    /// Not fullscreen: the key is not ours (Escape goes on to the page).
    Nothing,
}

/// Escape: a page's fullscreen is the page's (WebKit leaves it on Escape
/// itself); the window's F11 fullscreen is left here.
pub(super) fn on_escape(window: bool, page: bool) -> Leave {
    match (window, page) {
        (_, true) => Leave::Nothing,
        (true, false) => Leave::Window,
        (false, false) => Leave::Nothing,
    }
}

/// F11: leaves whichever fullscreen is on; `Nothing` means enter it.
pub(super) fn on_f11(window: bool, page: bool) -> Leave {
    match (window, page) {
        (_, true) => Leave::Page,
        (true, false) => Leave::Window,
        (false, false) => Leave::Nothing,
    }
}

/// The find bar and the window chrome fullscreen hides.
pub(super) struct PageTools {
    bar: gtk::SearchBar,
    entry: gtk::SearchEntry,
    label: gtk::Label,
    /// The sidebar and the toolbar, hidden while fullscreen.
    chrome: Vec<gtk::Widget>,
    /// Whether a page holds HTML5 fullscreen.
    page_fullscreen: Cell<bool>,
}

fn options(backwards: bool) -> u32 {
    let mut o = FindOptions::CASE_INSENSITIVE | FindOptions::WRAP_AROUND;
    if backwards {
        o |= FindOptions::BACKWARDS;
    }
    o.bits()
}

impl PageTools {
    /// The find bar (put it above the views) and the tools around it.
    pub(super) fn build(stack: &gtk::Stack, chrome: Vec<gtk::Widget>) -> PageTools {
        let entry = gtk::SearchEntry::builder()
            .placeholder_text("Find in page")
            .width_chars(30)
            .build();
        let label = gtk::Label::new(None);
        label.add_css_class("dim-label");
        let previous = gtk::Button::from_icon_name("go-up-symbolic");
        previous.set_tooltip_text(Some("Previous match (Shift+F3)"));
        let next = gtk::Button::from_icon_name("go-down-symbolic");
        next.set_tooltip_text(Some("Next match (F3)"));
        let row = gtk::Box::new(gtk::Orientation::Horizontal, 6);
        row.append(&entry);
        row.append(&previous);
        row.append(&next);
        row.append(&label);
        let bar = gtk::SearchBar::builder()
            .child(&row)
            .show_close_button(true)
            .build();
        bar.connect_entry(&entry);

        let page = stack.clone();
        let l = label.clone();
        entry.connect_search_changed(move |entry| search(&page, &l, &entry.text()));
        let page = stack.clone();
        entry.connect_activate(move |_| step(&page, false));
        let page = stack.clone();
        entry.connect_next_match(move |_| step(&page, false));
        let page = stack.clone();
        entry.connect_previous_match(move |_| step(&page, true));
        let page = stack.clone();
        next.connect_clicked(move |_| step(&page, false));
        let page = stack.clone();
        previous.connect_clicked(move |_| step(&page, true));
        let shift_enter = gtk::ShortcutController::new();
        let page = stack.clone();
        shift_enter.add_shortcut(gtk::Shortcut::new(
            gtk::ShortcutTrigger::parse_string("<Shift>Return"),
            Some(gtk::CallbackAction::new(move |_, _| {
                step(&page, true);
                glib::Propagation::Stop
            })),
        ));
        entry.add_controller(shift_enter);
        // Escape or the close button: the highlights go, the page has the keys.
        let page = stack.clone();
        let (e, l) = (entry.clone(), label.clone());
        bar.connect_search_mode_enabled_notify(move |bar| {
            if !bar.is_search_mode() {
                if let Some(view) = visible_view(&page) {
                    if let Some(find) = view.find_controller() {
                        find.search_finish();
                    }
                    view.grab_focus();
                }
                e.set_text("");
                l.set_text("");
            }
        });
        PageTools {
            bar,
            entry,
            label,
            chrome,
            page_fullscreen: Cell::new(false),
        }
    }

    /// The bar, to put in the window.
    pub(super) fn bar(&self) -> &gtk::SearchBar {
        &self.bar
    }

    /// Ctrl+F: the bar open, its text selected.
    pub(super) fn open(&self) {
        self.bar.set_search_mode(true);
        self.entry.grab_focus();
        self.entry.select_region(0, -1);
    }

    /// F3 / Shift+F3: the next or previous match; the bar opens if closed.
    pub(super) fn step(&self, stack: &gtk::Stack, backwards: bool) {
        if !self.bar.is_search_mode() || self.entry.text().is_empty() {
            self.open();
        } else {
            step(stack, backwards);
        }
    }

    /// Another tab is shown: the open bar searches it instead.
    pub(super) fn retarget(&self, view: &WebView) {
        if self.bar.is_search_mode() {
            search_in(view, &self.label, &self.entry.text());
        }
    }

    fn show_chrome(&self, shown: bool) {
        for w in &self.chrome {
            w.set_visible(shown);
        }
    }
}

fn search(stack: &gtk::Stack, label: &gtk::Label, text: &str) {
    if let Some(view) = visible_view(stack) {
        search_in(&view, label, text);
    }
}

fn search_in(view: &WebView, label: &gtk::Label, text: &str) {
    let Some(find) = view.find_controller() else {
        return;
    };
    if text.is_empty() {
        find.search_finish();
        label.set_text("");
        return;
    }
    find.count_matches(text, options(false), MAX_MATCHES);
    find.search(text, options(false), MAX_MATCHES);
}

fn step(stack: &gtk::Stack, backwards: bool) {
    let Some(find) = visible_view(stack).and_then(|v| v.find_controller()) else {
        return;
    };
    if backwards {
        find.search_previous();
    } else {
        find.search_next();
    }
}

/// The view's find controller reports to the bar while the view is shown;
/// its HTML5 fullscreen takes the window with it.
pub(super) fn wire(view: &WebView, shared: &Rc<Shared>) {
    if let Some(find) = view.find_controller() {
        // Weak: a strong view here is a cycle (view, its find controller,
        // this handler), and the view, with its web process, would outlive
        // its tab (closed or unloaded).
        let s = Rc::clone(shared);
        let v = view.downgrade();
        find.connect_counted_matches(move |_, count| {
            if let Some(w) = s.widgets.get() {
                if v.upgrade()
                    .is_some_and(|v| visible_view(&w.stack).as_ref() == Some(&v))
                {
                    w.tools.label.set_text(&match_label(count));
                }
            }
        });
        let s = Rc::clone(shared);
        let v = view.downgrade();
        find.connect_failed_to_find_text(move |_| {
            if let Some(w) = s.widgets.get() {
                if v.upgrade()
                    .is_some_and(|v| visible_view(&w.stack).as_ref() == Some(&v))
                {
                    w.tools.label.set_text(&match_label(0));
                }
            }
        });
    }
    let s = Rc::clone(shared);
    view.connect_enter_fullscreen(move |_| {
        if let Some(w) = s.widgets.get() {
            w.tools.page_fullscreen.set(true);
            w.tools.show_chrome(false);
            w.window.fullscreen();
        }
        false
    });
    let s = Rc::clone(shared);
    view.connect_leave_fullscreen(move |_| {
        if let Some(w) = s.widgets.get() {
            w.tools.page_fullscreen.set(false);
            w.tools.show_chrome(true);
            w.window.unfullscreen();
        }
        false
    });
}

/// F11.
pub(super) fn toggle_fullscreen(shared: &Shared) {
    let Some(w) = shared.widgets.get() else {
        return;
    };
    match on_f11(w.window.is_fullscreen(), w.tools.page_fullscreen.get()) {
        Leave::Page => leave_page_fullscreen(&w.stack),
        Leave::Window => {
            w.tools.show_chrome(true);
            w.window.unfullscreen();
        }
        Leave::Nothing => {
            w.tools.show_chrome(false);
            w.window.fullscreen();
        }
    }
}

/// Escape, window-wide: true when it left the window's fullscreen or stopped
/// the selected tab's load (else it goes on to the address bar, the find bar
/// or the page).
pub(super) fn escape(shared: &Shared) -> bool {
    let Some(w) = shared.widgets.get() else {
        return false;
    };
    match on_escape(w.window.is_fullscreen(), w.tools.page_fullscreen.get()) {
        Leave::Window => {
            w.tools.show_chrome(true);
            w.window.unfullscreen();
            true
        }
        Leave::Page | Leave::Nothing => {
            let in_page = gtk::prelude::RootExt::focus(&w.window).is_none_or(|f| f.is::<WebView>());
            if stops_on_escape(shared.loading.get(), in_page) {
                shared.emit_for_selected(UiEvent::StopRequested);
                true
            } else {
                false
            }
        }
    }
}

/// Escape stops the selected tab's load only while it loads and the page
/// has the keyboard: in the address bar, the find bar or a popover it
/// stays theirs (restore the address, close the bar or the popover).
pub(super) fn stops_on_escape(loading: bool, in_page: bool) -> bool {
    loading && in_page
}

fn leave_page_fullscreen(stack: &gtk::Stack) {
    if let Some(view) = visible_view(stack) {
        view.evaluate_javascript(
            "document.exitFullscreen()",
            None,
            None,
            None::<&gtk::gio::Cancellable>,
            |_| {},
        );
    }
}

/// Ctrl+P: the print dialog for the shown page.
pub(super) fn print(shared: &Shared) {
    if let Some(w) = shared.widgets.get() {
        if let Some(view) = visible_view(&w.stack) {
            PrintOperation::new(&view).run_dialog(Some(&w.window));
        }
    }
}

/// F12: the inspector for the shown page, opened (developer extras are
/// turned on first, so it works without the setting) or closed again.
pub(super) fn inspector(shared: &Shared) {
    let Some(w) = shared.widgets.get() else {
        return;
    };
    let Some(inspector) = visible_view(&w.stack).and_then(|v| v.inspector()) else {
        return;
    };
    if inspector.web_view().is_some() {
        inspector.close();
    } else {
        super::view::developer_extras_on(shared);
        inspector.show();
    }
}

/// FetchSource: the tab's main resource as text, answered as SourceFetched
/// (None when the tab or its resource is gone, or it cannot be read).
pub(super) fn fetch_source(shared: &Rc<Shared>, view: Option<WebView>, request: u64) {
    let uri = view
        .as_ref()
        .and_then(|v| v.uri())
        .map(|u| u.to_string())
        .unwrap_or_default();
    let Some(resource) = view.as_ref().and_then(|v| v.main_resource()) else {
        shared.outbox.emit(UiEvent::SourceFetched {
            request,
            uri,
            source: None,
        });
        return;
    };
    let s = Rc::clone(shared);
    resource.data(None::<&gtk::gio::Cancellable>, move |data| {
        let source = data
            .map(|bytes| String::from_utf8_lossy(&bytes).into_owned())
            .ok();
        s.outbox.emit(UiEvent::SourceFetched {
            request,
            uri,
            source,
        });
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_find_bar_counts_matches() {
        assert_eq!(match_label(0), "No matches");
        assert_eq!(match_label(1), "1 match");
        assert_eq!(match_label(7), "7 matches");
        assert_eq!(match_label(MAX_MATCHES), "1000+ matches");
    }

    #[test]
    fn escape_leaves_only_the_windows_own_fullscreen() {
        assert_eq!(on_escape(true, false), Leave::Window);
        assert_eq!(on_escape(true, true), Leave::Nothing);
        assert_eq!(on_escape(false, false), Leave::Nothing);
    }

    #[test]
    fn escape_stops_a_load_only_from_the_page() {
        assert!(stops_on_escape(true, true));
        assert!(!stops_on_escape(true, false));
        assert!(!stops_on_escape(false, true));
    }

    #[test]
    fn f11_leaves_a_pages_fullscreen_through_the_page() {
        assert_eq!(on_f11(true, true), Leave::Page);
        assert_eq!(on_f11(true, false), Leave::Window);
        assert_eq!(on_f11(false, false), Leave::Nothing);
    }

    #[test]
    fn find_options_are_case_insensitive_and_wrap() {
        let forward = FindOptions::from_bits_truncate(options(false));
        assert!(forward.contains(FindOptions::CASE_INSENSITIVE | FindOptions::WRAP_AROUND));
        assert!(!forward.contains(FindOptions::BACKWARDS));
        assert!(FindOptions::from_bits_truncate(options(true)).contains(FindOptions::BACKWARDS));
    }
}
