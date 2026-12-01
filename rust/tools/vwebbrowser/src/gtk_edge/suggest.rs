//! The address bar's dropdown. The data is the program's (suggest.vlt): the
//! edge numbers every edit the user makes (`edited`), reports it as
//! `AddressTyping`, and shows a `ShowSuggestions` only for its newest edit.
//!
//! The popover never takes the keyboard: it does not autohide (an autohiding
//! popover grabs), and neither it nor its list can be focused, so typing
//! stays in the address bar. Up and Down move the selection (captured
//! before the Entry sees them), Enter opens the selected row (else the typed
//! text, as before), Escape closes it and puts the page's address back, and
//! a click opens a row.
//!
//! It hangs from the bar at exactly the bar's width (#625): its rows'
//! labels ask for no width of their own (they ellipsize), the list is given
//! the bar's width, and while it is open a tick follows the bar as the
//! window resizes (and presents the popover again, as its parent does not).

use std::cell::{Cell, RefCell};
use std::rc::Rc;

use gtk4 as gtk;
use webkit6::prelude::*;

use crate::ui::{Suggestion, SuggestionKind, TabId, UiEvent};

/// The popover under the address bar, what it lists, and the edit count.
pub(super) struct Dropdown {
    popover: gtk::Popover,
    pub(super) list: gtk::ListBox,
    items: RefCell<Vec<Suggestion>>,
    /// The newest edit's number; an answer for any other is stale.
    seq: Cell<u64>,
    /// Set while the edge itself sets the text, so it is not an edit.
    muted: Cell<bool>,
    /// While open: the tick that keeps the list as wide as the bar.
    follow: RefCell<Option<gtk::TickCallbackId>>,
}

/// The popover's own CSS class: no padding and no border around its list,
/// so its edges are the list's (and so the bar's), whatever the theme.
const CSS_CLASS: &str = "vwb-suggest";
const CSS: &str = "popover.vwb-suggest > contents { padding: 0; border: none; }";

/// The bar's width as drawn: its border box. `width()` is the content box,
/// short of the entry's border and padding on both sides.
fn drawn_width(entry: &gtk::Entry) -> i32 {
    entry
        .compute_bounds(entry)
        .map_or_else(|| entry.width(), |b| b.width().round() as i32)
}

/// The list's width for a bar drawn `bar` wide: the bar's own (the
/// popover adds nothing around it), never below 1 (before the bar is laid
/// out).
pub(super) fn list_width(bar: i32) -> i32 {
    bar.max(1)
}

impl Dropdown {
    /// A hidden dropdown anchored under `entry`.
    pub(super) fn new(entry: &gtk::Entry) -> Self {
        let list = gtk::ListBox::new();
        list.set_selection_mode(gtk::SelectionMode::Single);
        list.set_activate_on_single_click(true);
        list.set_can_focus(false);
        let popover = gtk::Popover::builder()
            .autohide(false)
            .has_arrow(false)
            .can_focus(false)
            .position(gtk::PositionType::Bottom)
            .css_classes([CSS_CLASS])
            .child(&list)
            .build();
        let css = gtk::CssProvider::new();
        css.load_from_string(CSS);
        gtk::style_context_add_provider_for_display(
            &entry.display(),
            &css,
            gtk::STYLE_PROVIDER_PRIORITY_APPLICATION,
        );
        popover.set_parent(entry);
        Dropdown {
            popover,
            list,
            items: RefCell::new(Vec::new()),
            seq: Cell::new(0),
            muted: Cell::new(false),
            follow: RefCell::new(None),
        }
    }

    /// The list as wide as `entry` from now until it closes, following the
    /// bar when the window resizes.
    fn fit(&self, entry: &gtk::Entry) {
        let width = |e: &gtk::Entry| list_width(drawn_width(e));
        self.list.set_size_request(width(entry), -1);
        if self.follow.borrow().is_some() {
            return;
        }
        let (list, popover) = (self.list.clone(), self.popover.clone());
        let last = Rc::new(Cell::new(drawn_width(entry)));
        let id = entry.add_tick_callback(move |e, _| {
            if drawn_width(e) != last.get() {
                last.set(drawn_width(e));
                list.set_size_request(width(e), -1);
                // The Entry does not present a popover it does not know of
                // in its size-allocate, so this one is placed again here.
                popover.present();
            }
            gtk::glib::ControlFlow::Continue
        });
        *self.follow.borrow_mut() = Some(id);
    }

    /// A new edit by the user: its number.
    pub(super) fn edited(&self) -> u64 {
        let n = self.seq.get() + 1;
        self.seq.set(n);
        n
    }

    /// Whether the edge itself is setting the text.
    pub(super) fn muted(&self) -> bool {
        self.muted.get()
    }

    /// `text` into `entry` as the edge's change, not the user's edit.
    pub(super) fn set_text(&self, entry: &gtk::Entry, text: &str) {
        self.muted.set(true);
        entry.set_text(text);
        self.muted.set(false);
    }

    pub(super) fn is_open(&self) -> bool {
        self.popover.is_visible()
    }

    /// The program's answer for the edit `seq`: shown when it is the newest
    /// edit, hidden when it lists nothing.
    pub(super) fn show(&self, entry: &gtk::Entry, seq: u64, items: Vec<Suggestion>) {
        if seq != self.seq.get() {
            return;
        }
        if items.is_empty() {
            self.close();
            return;
        }
        self.list.remove_all();
        for item in &items {
            self.list.append(&row(item));
        }
        *self.items.borrow_mut() = items;
        self.fit(entry);
        self.popover.popup();
        // Belt and braces: the typing stays in the address bar.
        if !super::focus_within(entry) {
            entry.grab_focus_without_selecting();
        }
    }

    /// Hidden; any answer still on its way is stale from now on.
    pub(super) fn close(&self) {
        self.seq.set(self.seq.get() + 1);
        self.popover.popdown();
        if let Some(id) = self.follow.borrow_mut().take() {
            id.remove();
        }
        self.items.borrow_mut().clear();
        self.list.remove_all();
    }

    /// Up (`down` false) or Down: the selection moves, wrapping.
    pub(super) fn moved(&self, down: bool) {
        let current = self
            .list
            .selected_row()
            .and_then(|r| usize::try_from(r.index()).ok());
        let next = stepped(current, self.items.borrow().len(), down)
            .and_then(|i| i32::try_from(i).ok())
            .and_then(|i| self.list.row_at_index(i));
        self.list.select_row(next.as_ref());
    }

    /// The selected row's suggestion.
    pub(super) fn chosen(&self) -> Option<Suggestion> {
        self.list.selected_row().and_then(|r| self.at(r.index()))
    }

    /// The suggestion of row `index`.
    pub(super) fn at(&self, index: i32) -> Option<Suggestion> {
        let i = usize::try_from(index).ok()?;
        self.items.borrow().get(i).cloned()
    }
}

/// One row: the title (or the address) over the address and what choosing
/// it does.
fn row(item: &Suggestion) -> gtk::ListBoxRow {
    let (name, detail) = labels(item);
    let lines = gtk::Box::new(gtk::Orientation::Vertical, 0);
    // max_width_chars: an ellipsizing label still asks for its whole text
    // as its natural width, which widened the popover past the bar.
    let first = gtk::Label::builder()
        .label(name)
        .xalign(0.0)
        .ellipsize(gtk::pango::EllipsizeMode::End)
        .max_width_chars(1)
        .build();
    lines.append(&first);
    if !detail.is_empty() {
        let second = gtk::Label::builder()
            .label(detail)
            .xalign(0.0)
            .ellipsize(gtk::pango::EllipsizeMode::Middle)
            .max_width_chars(1)
            .css_classes(["dim-label", "caption"])
            .build();
        lines.append(&second);
    }
    gtk::ListBoxRow::builder()
        .child(&lines)
        .focusable(false)
        .build()
}

/// A row's two lines.
pub(super) fn labels(item: &Suggestion) -> (String, String) {
    let name = if item.title.trim().is_empty() {
        item.url.clone()
    } else {
        item.title.clone()
    };
    match &item.kind {
        SuggestionKind::Search(engine) if engine.is_empty() => (
            format!("Search for \u{201c}{}\u{201d}", item.title),
            String::new(),
        ),
        SuggestionKind::Search(engine) => (
            format!("Search {engine} for \u{201c}{}\u{201d}", item.title),
            String::new(),
        ),
        SuggestionKind::Switch(_) => (name, format!("Switch to tab \u{b7} {}", item.url)),
        SuggestionKind::Bookmark => (name, format!("\u{2605} {}", item.url)),
        SuggestionKind::History => (name, item.url.clone()),
    }
}

/// The selection after Up or Down among `len` rows, wrapping (None for no
/// rows).
pub(super) fn stepped(current: Option<usize>, len: usize, down: bool) -> Option<usize> {
    if len == 0 {
        return None;
    }
    Some(match (current, down) {
        (None, true) => 0,
        (None, false) => len - 1,
        (Some(i), true) => (i + 1) % len,
        (Some(i), false) => (i + len - 1) % len,
    })
}

/// What choosing `item` in the address bar of `tab` asks of the program: a
/// switch to the tab showing it, else its address (a search's is the search
/// URL) as if typed.
pub(super) fn event_for(tab: TabId, item: &Suggestion) -> UiEvent {
    match item.kind {
        SuggestionKind::Switch(other) => UiEvent::SelectRequested(other),
        _ => UiEvent::AddressEntered(tab, item.url.clone()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn item(kind: SuggestionKind, title: &str) -> Suggestion {
        Suggestion {
            title: title.to_string(),
            url: "https://a.test/".to_string(),
            kind,
        }
    }

    #[test]
    fn the_list_is_as_wide_as_the_bar() {
        assert_eq!(list_width(771), 771);
        assert_eq!(list_width(1), 1);
        assert_eq!(list_width(0), 1);
    }

    #[test]
    fn up_and_down_wrap() {
        assert_eq!(stepped(None, 0, true), None);
        assert_eq!(stepped(None, 3, true), Some(0));
        assert_eq!(stepped(None, 3, false), Some(2));
        assert_eq!(stepped(Some(2), 3, true), Some(0));
        assert_eq!(stepped(Some(0), 3, false), Some(2));
        assert_eq!(stepped(Some(1), 3, true), Some(2));
    }

    #[test]
    fn choosing_switches_tabs_or_enters_the_address() {
        let tab = TabId { id: 1 };
        let other = TabId { id: 4 };
        assert_eq!(
            event_for(tab, &item(SuggestionKind::Switch(other), "A")),
            UiEvent::SelectRequested(other)
        );
        let search = Suggestion {
            title: "exa".to_string(),
            url: "https://s.test/?q=exa".to_string(),
            kind: SuggestionKind::Search(String::new()),
        };
        assert_eq!(
            event_for(tab, &search),
            UiEvent::AddressEntered(tab, "https://s.test/?q=exa".to_string())
        );
        assert_eq!(
            event_for(tab, &item(SuggestionKind::History, "A")),
            UiEvent::AddressEntered(tab, "https://a.test/".to_string())
        );
    }

    #[test]
    fn rows_name_the_page_and_what_choosing_does() {
        assert_eq!(
            labels(&item(SuggestionKind::History, "")),
            ("https://a.test/".to_string(), "https://a.test/".to_string())
        );
        assert_eq!(
            labels(&item(SuggestionKind::Search(String::new()), "exa")).0,
            "Search for \u{201c}exa\u{201d}"
        );
        assert_eq!(
            labels(&item(
                SuggestionKind::Search("Wikipedia".to_string()),
                "exa"
            ))
            .0,
            "Search Wikipedia for \u{201c}exa\u{201d}"
        );
        assert!(
            labels(&item(SuggestionKind::Switch(TabId { id: 2 }), "A"))
                .1
                .starts_with("Switch to tab")
        );
    }
}
