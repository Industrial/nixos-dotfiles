//! The command palette (Ctrl+Shift+P; Ctrl+Shift+A is tab search, the
//! same palette over the open tabs alone). The rows are the program's
//! (palette.vlt): the edge numbers every edit of its search field, reports
//! it as PaletteTyping (opening it is the empty text), and shows a
//! ShowPalette only for its newest edit while open.
//!
//! Up and Down move the selection, Enter chooses it (else the first row), a
//! click chooses a row, Escape closes. Choosing runs a keymap action as its
//! shortcut would (`act`), switches to a tab, or loads an address in the
//! selected tab.

use std::cell::{Cell, RefCell};
use std::rc::Rc;

use gtk::glib;
use gtk4 as gtk;
use webkit6::prelude::*;

use super::Shared;
use crate::ui::{PaletteItem, Pick, UiEvent};

const PLACEHOLDER: &str = "Type a command, a tab, a bookmark or a page";

pub(super) struct Palette {
    popover: gtk::Popover,
    entry: gtk::SearchEntry,
    list: gtk::ListBox,
    items: RefCell<Vec<PaletteItem>>,
    /// The newest edit's number; an answer for any other is stale.
    seq: Cell<u64>,
    /// Set while the edge itself clears the field.
    muted: Cell<bool>,
    /// Opened as tab search (Ctrl+Shift+A, #506): the open tabs alone.
    tabs_only: Cell<bool>,
}

impl Palette {
    /// A hidden palette under `anchor` (the address bar).
    pub(super) fn new(anchor: &gtk::Entry) -> Self {
        let entry = gtk::SearchEntry::builder()
            .placeholder_text(PLACEHOLDER)
            .build();
        let list = gtk::ListBox::new();
        list.set_selection_mode(gtk::SelectionMode::Single);
        list.set_activate_on_single_click(true);
        let scroller = gtk::ScrolledWindow::builder()
            .hscrollbar_policy(gtk::PolicyType::Never)
            .max_content_height(420)
            .propagate_natural_height(true)
            .child(&list)
            .build();
        let column = gtk::Box::new(gtk::Orientation::Vertical, 4);
        column.append(&entry);
        column.append(&scroller);
        let popover = gtk::Popover::builder()
            .has_arrow(false)
            .position(gtk::PositionType::Bottom)
            .child(&column)
            .build();
        popover.set_parent(anchor);
        Palette {
            popover,
            entry,
            list,
            items: RefCell::new(Vec::new()),
            seq: Cell::new(0),
            muted: Cell::new(false),
            tabs_only: Cell::new(false),
        }
    }

    fn edited(&self) -> u64 {
        let n = self.seq.get() + 1;
        self.seq.set(n);
        n
    }

    /// Ctrl+Shift+P (or, `tabs_only`, Ctrl+Shift+A): opened empty, every
    /// row listed.
    pub(super) fn open(&self, s: &Shared, tabs_only: bool) -> bool {
        if s.selected.get().is_none() {
            return false;
        }
        self.tabs_only.set(tabs_only);
        self.entry.set_placeholder_text(Some(if tabs_only {
            "Type a tab's title or address"
        } else {
            PLACEHOLDER
        }));
        self.muted.set(true);
        self.entry.set_text("");
        self.muted.set(false);
        self.list.remove_all();
        self.items.borrow_mut().clear();
        if let Some(w) = s.widgets.get() {
            self.popover.set_size_request(w.entry.width().max(480), -1);
        }
        self.popover.popup();
        self.entry.grab_focus();
        self.typed(s);
        true
    }

    fn typed(&self, s: &Shared) {
        let seq = self.edited();
        let text = self.entry.text().to_string();
        let tabs_only = self.tabs_only.get();
        s.emit_for_selected(move |tab| UiEvent::PaletteTyping {
            tab,
            seq,
            text,
            tabs_only,
        });
    }

    /// The program's rows for the edit `seq`.
    pub(super) fn show(&self, seq: u64, items: Vec<PaletteItem>) {
        if seq != self.seq.get() || !self.popover.is_visible() {
            return;
        }
        self.list.remove_all();
        for item in &items {
            self.list.append(&row(item));
        }
        *self.items.borrow_mut() = items;
        self.list.select_row(self.list.row_at_index(0).as_ref());
    }

    fn moved(&self, down: bool) {
        let current = self
            .list
            .selected_row()
            .and_then(|r| usize::try_from(r.index()).ok());
        let next = super::suggest::stepped(current, self.items.borrow().len(), down)
            .and_then(|i| i32::try_from(i).ok())
            .and_then(|i| self.list.row_at_index(i));
        self.list.select_row(next.as_ref());
    }

    fn at(&self, index: i32) -> Option<PaletteItem> {
        let i = usize::try_from(index).ok()?;
        self.items.borrow().get(i).cloned()
    }

    /// The row `index` chosen: the palette closes, then it happens.
    fn choose(&self, s: &Shared, index: i32) {
        let Some(item) = self.at(index) else {
            return;
        };
        self.popover.popdown();
        match item.pick {
            Pick::Run(action) => {
                super::act(s, action);
            }
            Pick::SwitchTo(tab) => {
                // A tab of another window: that window comes up.
                let at = s.placement.borrow().get(&tab).copied();
                if let Some(w) = at
                    .filter(|w| *w != s.window)
                    .and_then(|w| s.windows.borrow().get(&w).cloned())
                    .and_then(|o| o.widgets.get().map(|w| w.window.clone()))
                {
                    w.present();
                }
                s.outbox.emit(UiEvent::SelectRequested(tab))
            }
            Pick::MoveTo { tab, window } => s
                .outbox
                .emit(UiEvent::MoveToWindowRequested { tab, window }),
            Pick::NewTabIn(key) => s.outbox.emit(UiEvent::NewTabInRequested(key)),
            Pick::ReopenIn(container) => {
                s.emit_for_selected(move |tab| UiEvent::ReopenInRequested { tab, container })
            }
            Pick::Load(url) => {
                s.emit_for_selected(move |tab| UiEvent::AddressEntered(tab, url));
                if let Some(view) = s.widgets.get().and_then(|w| super::visible_view(&w.stack)) {
                    view.grab_focus();
                }
            }
        }
    }
}

/// One row: the title over its keys or address.
fn row(item: &PaletteItem) -> gtk::ListBoxRow {
    let lines = gtk::Box::new(gtk::Orientation::Vertical, 0);
    lines.append(
        &gtk::Label::builder()
            .label(item.title.as_str())
            .xalign(0.0)
            .ellipsize(gtk::pango::EllipsizeMode::End)
            .build(),
    );
    if !item.detail.is_empty() {
        lines.append(
            &gtk::Label::builder()
                .label(item.detail.as_str())
                .xalign(0.0)
                .ellipsize(gtk::pango::EllipsizeMode::Middle)
                .css_classes(["dim-label", "caption"])
                .build(),
        );
    }
    gtk::ListBoxRow::builder()
        .child(&lines)
        .focusable(false)
        .build()
}

/// The palette's signals; `palette` is the one in `shared.widgets`.
pub(super) fn wire(palette: &Palette, shared: &Rc<Shared>) {
    fn of(s: &Shared) -> Option<&Palette> {
        s.widgets.get().map(|w| &w.palette)
    }
    let s = Rc::clone(shared);
    palette.entry.connect_changed(move |_| {
        if let Some(p) = of(&s).filter(|p| !p.muted.get()) {
            p.typed(&s);
        }
    });
    let s = Rc::clone(shared);
    palette.entry.connect_activate(move |_| {
        if let Some(p) = of(&s) {
            let index = p.list.selected_row().map_or(0, |r| r.index());
            p.choose(&s, index);
        }
    });
    let s = Rc::clone(shared);
    palette.entry.connect_stop_search(move |_| {
        if let Some(p) = of(&s) {
            p.popover.popdown();
        }
    });
    let s = Rc::clone(shared);
    palette.list.connect_row_activated(move |_, row| {
        if let Some(p) = of(&s) {
            p.choose(&s, row.index());
        }
    });
    // Closed (chosen, Escape, a click elsewhere): late answers are stale.
    let s = Rc::clone(shared);
    palette.popover.connect_closed(move |_| {
        if let Some(p) = of(&s) {
            p.edited();
        }
    });
    let keys = gtk::EventControllerKey::new();
    keys.set_propagation_phase(gtk::PropagationPhase::Capture);
    let s = Rc::clone(shared);
    keys.connect_key_pressed(move |_, key, _, _| {
        let Some(p) = of(&s) else {
            return glib::Propagation::Proceed;
        };
        match key {
            gtk::gdk::Key::Down => p.moved(true),
            gtk::gdk::Key::Up => p.moved(false),
            _ => return glib::Propagation::Proceed,
        }
        glib::Propagation::Stop
    });
    palette.entry.add_controller(keys);
}
