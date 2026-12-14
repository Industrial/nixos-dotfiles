//! Injected content: the scripts and style sheets the program sends
//! (`SetUserContent`), kept per group and put on every view's own
//! `UserContentManager` (each view has one, `view::content_manager`, which
//! also carries the content filters).
//!
//! This is the one way anything is injected into pages: user scripts and
//! styles (#499, group `userscripts`), and later the scriptlet filters
//! (#523) and forced dark mode (#504), each under its own group, so one
//! feature's update never disturbs another's. A group's set replaces its
//! last one; the manager is rebuilt from every group, in group-name order
//! (WebKit has no per-item update that keeps the order). A change applies
//! to each view's next load; the page now showing keeps what it has.
//!
//! An item's `allow` list must not be empty: WebKit reads an empty list as
//! every page, internal ones included, so such an item is dropped here
//! whatever the program meant.

use std::collections::BTreeMap;

use webkit6::prelude::*;
use webkit6::{
    UserContentInjectedFrames, UserContentManager, UserScript, UserScriptInjectionTime,
    UserStyleLevel, UserStyleSheet,
};

use super::Shared;
use crate::ui::{Frames, Injected, RunAt, StyleLevel, UserContent, World};

/// Every group's items, as last sent.
#[derive(Default)]
pub(super) struct Injection {
    groups: BTreeMap<String, Vec<UserContent>>,
}

impl Injection {
    /// `group`'s new set (only the usable items); an empty one is removed.
    fn replace(&mut self, group: String, items: Vec<UserContent>) {
        let kept = usable(items);
        if kept.is_empty() {
            self.groups.remove(&group);
        } else {
            self.groups.insert(group, kept);
        }
    }

    fn items(&self) -> impl Iterator<Item = &UserContent> {
        self.groups.values().flatten()
    }
}

/// The items WebKit can be given safely: a non-empty allow list.
fn usable(items: Vec<UserContent>) -> Vec<UserContent> {
    items.into_iter().filter(|i| !i.allow.is_empty()).collect()
}

/// The program's `SetUserContent`: the group's new set, on every wired view
/// (tabs and stashed children) and on every view made from now on.
pub(super) fn set(shared: &Shared, group: String, items: Vec<UserContent>) {
    shared.injection.borrow_mut().replace(group, items);
    let views: Vec<_> = shared.tags.borrow().keys().cloned().collect();
    for view in views {
        if let Some(manager) = view.user_content_manager() {
            apply(shared, &manager);
        }
    }
}

/// `manager` gets exactly the injected items (its content filters are not
/// touched).
pub(super) fn apply(shared: &Shared, manager: &UserContentManager) {
    manager.remove_all_scripts();
    manager.remove_all_style_sheets();
    // The security-key shim and its relay (webauthn.rs registers the handler
    // they lead to): the browser's own, on every view, whatever the groups say.
    for item in crate::webauthn::content() {
        add(manager, &item);
    }
    for item in shared.injection.borrow().items() {
        add(manager, item);
    }
}

fn add(manager: &UserContentManager, item: &UserContent) {
    let allow: Vec<&str> = item.allow.iter().map(String::as_str).collect();
    let block: Vec<&str> = item.block.iter().map(String::as_str).collect();
    let frames = match item.frames {
        Frames::AllFrames => UserContentInjectedFrames::AllFrames,
        Frames::TopFrame => UserContentInjectedFrames::TopFrame,
    };
    match &item.injected {
        Injected::Script(at, world) => {
            let time = match at {
                RunAt::DocumentStart => UserScriptInjectionTime::Start,
                RunAt::DocumentEnd => UserScriptInjectionTime::End,
            };
            let script = match world {
                World::Page => UserScript::new(&item.source, frames, time, &allow, &block),
                World::Isolated(name) => {
                    UserScript::for_world(&item.source, frames, time, name, &allow, &block)
                }
            };
            manager.add_script(&script);
        }
        Injected::Style(level) => {
            let level = match level {
                StyleLevel::UserLevel => UserStyleLevel::User,
                StyleLevel::AuthorLevel => UserStyleLevel::Author,
            };
            let sheet = UserStyleSheet::new(&item.source, frames, level, &allow, &block);
            manager.add_style_sheet(&sheet);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn item(id: &str, allow: &[&str]) -> UserContent {
        UserContent {
            id: id.to_string(),
            source: String::new(),
            injected: Injected::Style(StyleLevel::UserLevel),
            frames: Frames::AllFrames,
            allow: allow.iter().map(|a| (*a).to_string()).collect(),
            block: Vec::new(),
        }
    }

    #[test]
    fn an_item_with_no_allow_list_is_never_injected() {
        let kept = usable(vec![item("a", &["*://*/*"]), item("b", &[])]);
        assert_eq!(kept.len(), 1);
        assert_eq!(kept[0].id, "a");
    }

    #[test]
    fn a_group_replaces_only_its_own_set_and_an_empty_one_goes() {
        let mut injection = Injection::default();
        injection.replace("userscripts".into(), vec![item("a", &["*://*/*"])]);
        injection.replace("dark".into(), vec![item("d", &["*://*/*"])]);
        injection.replace("userscripts".into(), vec![item("b", &["*://*/*"])]);
        let ids: Vec<_> = injection.items().map(|i| i.id.as_str()).collect();
        assert_eq!(ids, ["d", "b"]);
        injection.replace("dark".into(), Vec::new());
        let ids: Vec<_> = injection.items().map(|i| i.id.as_str()).collect();
        assert_eq!(ids, ["b"]);
    }
}
