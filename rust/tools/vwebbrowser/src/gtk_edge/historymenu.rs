//! The Back and Forward buttons' history menus (#711).
//!
//! A right-click or a long-press on Back or Forward (or the keymap's
//! BackMenu / ForwardMenu, Shift+Alt+Left / Right) lists that direction of
//! the selected tab's back/forward list, nearest first and at most
//! [`MAX_ENTRIES`], in a popover under the button. Arrows move, Enter or a
//! click picks, Escape closes. A pick is the program's: `HistoryStep`, which
//! steps the tab's navigation machine and answers `GoToHistory`.

use std::cell::RefCell;
use std::rc::Rc;

use gtk4 as gtk;
use webkit6::WebView;
use webkit6::prelude::*;

use super::{Shared, visible_view};
use crate::ui::UiEvent;

/// The most entries a menu lists.
pub(super) const MAX_ENTRIES: usize = 15;

/// How far the `i`-th entry (0: the nearest) of a direction is: negative
/// back, positive forward.
pub(super) fn steps_of(back: bool, i: usize) -> i32 {
    let n = i32::try_from(i).unwrap_or(i32::MAX - 1) + 1;
    if back { -n } else { n }
}

/// An entry's words: its title, or its address when it has none.
pub(super) fn label_of(title: Option<&str>, uri: Option<&str>) -> String {
    title
        .filter(|t| !t.trim().is_empty())
        .or(uri)
        .unwrap_or_default()
        .to_string()
}

/// One direction of the view's history: (steps, words), nearest first.
fn entries(view: &WebView, back: bool) -> Vec<(i32, String)> {
    let Some(list) = view.back_forward_list() else {
        return Vec::new();
    };
    (0..MAX_ENTRIES)
        .map_while(|i| {
            let steps = steps_of(back, i);
            list.nth_item(steps).map(|item| {
                let (title, uri) = (item.title(), item.uri());
                (steps, label_of(title.as_deref(), uri.as_deref()))
            })
        })
        .collect()
}

/// One button's menu: a popover with a list, and the steps of its rows.
struct Menu {
    popover: gtk::Popover,
    list: gtk::ListBox,
    steps: Rc<RefCell<Vec<i32>>>,
}

impl Menu {
    fn build(shared: &Rc<Shared>, button: &gtk::Button, back: bool) -> Menu {
        let list = gtk::ListBox::builder()
            .selection_mode(gtk::SelectionMode::None)
            .activate_on_single_click(true)
            .build();
        let popover = gtk::Popover::builder().child(&list).has_arrow(true).build();
        popover.set_parent(button);
        let steps = Rc::new(RefCell::new(Vec::new()));
        let (s, p, st) = (Rc::clone(shared), popover.clone(), Rc::clone(&steps));
        list.connect_row_activated(move |_, row| {
            let picked = usize::try_from(row.index())
                .ok()
                .and_then(|i| st.borrow().get(i).copied());
            p.popdown();
            if let Some(steps) = picked {
                s.emit_for_selected(|tab| UiEvent::HistoryStep { tab, steps });
            }
        });
        // A right-click, or a long press (touch, or a held button 1).
        let right = gtk::GestureClick::builder().button(3).build();
        let s = Rc::clone(shared);
        right.connect_pressed(move |g, _, _, _| {
            g.set_state(gtk::EventSequenceState::Claimed);
            open_on(&s, back);
        });
        button.add_controller(right);
        let long = gtk::GestureLongPress::new();
        let s = Rc::clone(shared);
        long.connect_pressed(move |g, _, _| {
            // Claimed, so the button's own click does not follow.
            g.set_state(gtk::EventSequenceState::Claimed);
            open_on(&s, back);
        });
        button.add_controller(long);
        Menu {
            popover,
            list,
            steps,
        }
    }

    fn show(&self, entries: Vec<(i32, String)>) {
        self.list.remove_all();
        for (_, words) in &entries {
            let label = gtk::Label::builder()
                .label(words)
                .xalign(0.0)
                .max_width_chars(60)
                .ellipsize(gtk::pango::EllipsizeMode::End)
                .build();
            self.list.append(&label);
        }
        *self.steps.borrow_mut() = entries.into_iter().map(|(n, _)| n).collect();
        self.popover.popup();
        if let Some(first) = self.list.row_at_index(0) {
            first.grab_focus();
        }
    }
}

/// The two menus, built with the toolbar.
pub(super) struct Menus {
    back: Menu,
    forward: Menu,
}

impl Menus {
    pub(super) fn build(shared: &Rc<Shared>, back: &gtk::Button, forward: &gtk::Button) -> Menus {
        Menus {
            back: Menu::build(shared, back, true),
            forward: Menu::build(shared, forward, false),
        }
    }

    /// Open a direction's menu for the visible page; false (nothing shown)
    /// when that direction has no history.
    pub(super) fn open(&self, stack: &gtk::Stack, back: bool) -> bool {
        let found = visible_view(stack)
            .map(|v| entries(&v, back))
            .unwrap_or_default();
        if found.is_empty() {
            return false;
        }
        let menu = if back { &self.back } else { &self.forward };
        menu.show(found);
        true
    }
}

/// The menu for `back` (else forward) of the window `shared` belongs to.
pub(super) fn open_on(shared: &Shared, back: bool) -> bool {
    shared
        .widgets
        .get()
        .is_some_and(|w| w.history.open(&w.stack, back))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn steps_count_from_the_nearest_entry_outward() {
        assert_eq!(steps_of(true, 0), -1);
        assert_eq!(steps_of(true, 1), -2);
        assert_eq!(steps_of(false, 0), 1);
        assert_eq!(steps_of(false, 14), 15);
    }

    #[test]
    fn an_entry_reads_as_its_title_else_its_address() {
        assert_eq!(label_of(Some("B page"), Some("https://b.test/")), "B page");
        assert_eq!(
            label_of(Some("  "), Some("https://b.test/")),
            "https://b.test/"
        );
        assert_eq!(label_of(None, Some("https://b.test/")), "https://b.test/");
        assert_eq!(label_of(None, None), "");
    }
}
