//! Containers (#495): where each container's network session keeps its
//! data, and the toolbar's container menu ("New tab in ...").
//!
//! The sessions themselves are the registry's (`gtk_edge::session`): one
//! per container key, made on first use. Default (key "") keeps the
//! directories the browser always had; another container's live under
//! `containers/<key>` in the same XDG data and cache directories.

use std::path::{Path, PathBuf};
use std::rc::Rc;

use gtk::prelude::*;
use gtk4 as gtk;

use super::Shared;
use crate::ui::{Container, UiEvent};

/// The name Default shows in the menu.
const DEFAULT_NAME: &str = "Default";

/// A key as a directory name: only lower-case letters, digits and '-' (the
/// keys settings make, `container_key`). Anything else (a hand-edited
/// session table) is dropped, so a key never leaves `containers/`.
pub(super) fn safe_key(key: &str) -> String {
    let kept: String = key
        .chars()
        .filter(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || *c == '-')
        .collect();
    if kept.is_empty() && !key.is_empty() {
        "unnamed".to_string()
    } else {
        kept
    }
}

/// The data and cache directories of the container `key` under the app's
/// own `data` and `cache` directories.
pub(super) fn dirs(data: &Path, cache: &Path, key: &str) -> (PathBuf, PathBuf) {
    let key = safe_key(key);
    if key.is_empty() {
        (data.to_path_buf(), cache.to_path_buf())
    } else {
        (
            data.join("containers").join(&key),
            cache.join("containers").join(&key),
        )
    }
}

/// The toolbar's container menu: hidden until containers are configured.
pub(super) struct Menu {
    button: gtk::MenuButton,
    list: gtk::Box,
}

impl Menu {
    pub(super) fn build() -> Self {
        let list = gtk::Box::new(gtk::Orientation::Vertical, 2);
        let popover = gtk::Popover::builder().child(&list).build();
        let button = gtk::MenuButton::builder()
            .icon_name("tab-new-symbolic")
            .tooltip_text("New tab in a container")
            .popover(&popover)
            .visible(false)
            .build();
        Menu { button, list }
    }

    pub(super) fn button(&self) -> &gtk::MenuButton {
        &self.button
    }

    /// The menu for `containers` (SetContainers): Default, then each one.
    pub(super) fn set(&self, shared: &Rc<Shared>, containers: &[Container]) {
        while let Some(child) = self.list.first_child() {
            self.list.remove(&child);
        }
        let all = std::iter::once((String::new(), DEFAULT_NAME.to_string()))
            .chain(containers.iter().map(|c| (c.key.clone(), c.name.clone())));
        for (key, name) in all {
            let item = gtk::Button::builder()
                .label(format!("New tab in {name}"))
                .css_classes(["flat"])
                .build();
            let (s, popover) = (Rc::clone(shared), self.button.popover());
            item.connect_clicked(move |_| {
                if let Some(p) = &popover {
                    p.popdown();
                }
                s.outbox.emit(UiEvent::NewTabInRequested(key.clone()));
            });
            self.list.append(&item);
        }
        self.button.set_visible(!containers.is_empty());
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn default_keeps_the_app_dirs_and_others_live_under_containers() {
        let (data, cache) = (Path::new("/d/vwebbrowser"), Path::new("/c/vwebbrowser"));
        assert_eq!(
            dirs(data, cache, ""),
            (data.to_path_buf(), cache.to_path_buf())
        );
        assert_eq!(
            dirs(data, cache, "my-work"),
            (
                PathBuf::from("/d/vwebbrowser/containers/my-work"),
                PathBuf::from("/c/vwebbrowser/containers/my-work")
            )
        );
    }

    #[test]
    fn a_key_never_leaves_the_containers_dir() {
        assert_eq!(safe_key("../../etc"), "etc");
        assert_eq!(safe_key("/"), "unnamed");
        assert_eq!(safe_key("Work"), "ork");
        assert_eq!(safe_key(""), "");
    }
}
