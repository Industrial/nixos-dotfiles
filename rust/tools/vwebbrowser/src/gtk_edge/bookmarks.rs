//! The star in the address bar and its popover. The data is the program's
//! (bookmarks.vlt): the star shows what `SetBookmarked` last said for the
//! selected tab, and the popover edits what `EditBookmark` sent, answering
//! with `BookmarkEdited` (Done, or Enter in the title) or `BookmarkRemoved`.

use std::cell::RefCell;
use std::collections::HashSet;
use std::rc::Rc;

use gtk4 as gtk;
use webkit6::prelude::*;

use super::Shared;
use crate::ui::{FolderChoice, TabId, UiEvent};

/// The star's icon and tooltip, bookmarked and not.
const STARRED: (&str, &str) = ("starred-symbolic", "Edit this bookmark (Ctrl+D)");
const UNSTARRED: (&str, &str) = ("non-starred-symbolic", "Bookmark this page (Ctrl+D)");

/// The tabs whose page is bookmarked, as the program last said.
#[derive(Default)]
pub(super) struct Stars(RefCell<HashSet<TabId>>);

impl Stars {
    pub(super) fn set(&self, tab: TabId, on: bool) {
        let mut stars = self.0.borrow_mut();
        if on {
            stars.insert(tab);
        } else {
            stars.remove(&tab);
        }
    }

    pub(super) fn is_on(&self, tab: TabId) -> bool {
        self.0.borrow().contains(&tab)
    }
}

/// The star as bookmarked (`on`) or not.
pub(super) fn show(star: &gtk::Button, on: bool) {
    let (icon, tip) = if on { STARRED } else { UNSTARRED };
    star.set_icon_name(icon);
    star.set_tooltip_text(Some(tip));
}

/// A new star button, not bookmarked, with its (empty) popover.
pub(super) fn star() -> (gtk::Button, gtk::Popover) {
    let star = gtk::Button::from_icon_name(UNSTARRED.0);
    star.set_tooltip_text(Some(UNSTARRED.1));
    let popover = gtk::Popover::new();
    popover.set_parent(&star);
    (star, popover)
}

/// The popover for the bookmark `id`: its title, its folder (the top level
/// first), Remove and Done.
pub(super) fn edit(
    shared: &Rc<Shared>,
    popover: &gtk::Popover,
    id: u64,
    title: &str,
    folder: Option<u64>,
    folders: &[FolderChoice],
) {
    let entry = gtk::Entry::builder().text(title).width_chars(36).build();
    let mut names = vec!["Bookmarks"];
    names.extend(folders.iter().map(|f| f.name.as_str()));
    let picker = gtk::DropDown::from_strings(&names);
    let chosen = folder
        .and_then(|f| folders.iter().position(|c| c.id == f))
        .map_or(0, |i| i + 1);
    picker.set_selected(u32::try_from(chosen).unwrap_or(0));
    let ids: Vec<Option<u64>> = std::iter::once(None)
        .chain(folders.iter().map(|f| Some(f.id)))
        .collect();

    let remove = gtk::Button::with_label("Remove");
    let done = gtk::Button::with_label("Done");
    done.add_css_class("suggested-action");
    let buttons = gtk::Box::new(gtk::Orientation::Horizontal, 6);
    buttons.set_halign(gtk::Align::End);
    buttons.append(&remove);
    buttons.append(&done);
    let body = gtk::Box::builder()
        .orientation(gtk::Orientation::Vertical)
        .spacing(6)
        .margin_top(6)
        .margin_bottom(6)
        .margin_start(6)
        .margin_end(6)
        .build();
    body.append(&gtk::Label::new(Some("Bookmark")));
    body.append(&entry);
    body.append(&picker);
    body.append(&buttons);
    popover.set_child(Some(&body));

    let save = {
        let (s, p, entry, picker) = (
            Rc::clone(shared),
            popover.clone(),
            entry.clone(),
            picker.clone(),
        );
        Rc::new(move || {
            let index = usize::try_from(picker.selected()).unwrap_or(0);
            let folder = ids.get(index).copied().flatten();
            s.outbox.emit(UiEvent::BookmarkEdited {
                id,
                title: entry.text().to_string(),
                folder,
            });
            p.popdown();
        })
    };
    let on_done = Rc::clone(&save);
    done.connect_clicked(move |_| on_done());
    entry.connect_activate(move |_| save());
    let (s, p) = (Rc::clone(shared), popover.clone());
    remove.connect_clicked(move |_| {
        s.outbox.emit(UiEvent::BookmarkRemoved(id));
        p.popdown();
    });
    popover.popup();
    entry.grab_focus();
}
