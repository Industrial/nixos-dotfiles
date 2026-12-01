//! Links in another tab (#632): a middle-click opens the link as a
//! background child tab, and a link's context menu gets items for a child
//! tab, a container and a private window, above WebKit's own (which stay:
//! "Copy Link Address" is WebKit's). Both become `OpenLinkRequested`; the
//! program decides the rest (tabs.vlt `open_link`).

use std::rc::Rc;

use gtk::gio;
use gtk4 as gtk;
use webkit6::prelude::*;
use webkit6::{
    ContextMenu, ContextMenuItem, NavigationPolicyDecision, NavigationType, PolicyDecision,
    PolicyDecisionType,
};

use crate::ui::{Container, LinkTarget};

/// The middle mouse button, as WebKit numbers it.
const MIDDLE: u32 = 2;

/// One of the menu's own entries: an item, or a submenu of items.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) enum Entry {
    Item(String, LinkTarget),
    Submenu(String, Vec<(String, LinkTarget)>),
}

/// Whether a link to `uri` can open in another tab: a web address. A
/// `javascript:`, `mailto:` or internal link stays the page's business.
pub(super) fn opens(uri: &str) -> bool {
    let lower = uri.to_ascii_lowercase();
    lower.starts_with("https://") || lower.starts_with("http://")
}

/// The address a navigation opens in a background child tab: a link
/// clicked with the middle button, to a web address.
pub(super) fn middle_click(button: u32, link_clicked: bool, uri: &str) -> Option<String> {
    (button == MIDDLE && link_clicked && opens(uri)).then(|| uri.to_string())
}

/// `middle_click` for a WebKit policy decision (a navigation, or the new
/// window a middle-click may ask for).
pub(super) fn middle_clicked(
    decision: &PolicyDecision,
    kind: PolicyDecisionType,
) -> Option<String> {
    if !matches!(
        kind,
        PolicyDecisionType::NavigationAction | PolicyDecisionType::NewWindowAction
    ) {
        return None;
    }
    let action = decision
        .downcast_ref::<NavigationPolicyDecision>()?
        .navigation_action()?;
    let uri = action.request()?.uri()?.to_string();
    middle_click(
        action.mouse_button(),
        action.navigation_type() == NavigationType::LinkClicked,
        &uri,
    )
}

/// The menu's own entries for what was right-clicked: none unless it is a
/// link to a web address (`link`). Containers are offered when any are
/// configured (Default first), never in a private window (its tabs all use
/// the private session).
pub(super) fn entries(link: Option<&str>, containers: &[Container], private: bool) -> Vec<Entry> {
    if !link.is_some_and(opens) {
        return Vec::new();
    }
    let mut out = vec![Entry::Item(
        "Open Link in Child Tab".to_string(),
        LinkTarget::Child,
    )];
    if !private && !containers.is_empty() {
        let each = std::iter::once((
            crate::containers::DEFAULT_NAME.to_string(),
            LinkTarget::Container(String::new()),
        ))
        .chain(
            containers
                .iter()
                .map(|c| (c.name.clone(), LinkTarget::Container(c.key.clone()))),
        )
        .collect();
        out.push(Entry::Submenu("Open Link in Container".to_string(), each));
    }
    out.push(Entry::Item(
        "Open Link in Private Window".to_string(),
        LinkTarget::Private,
    ));
    out
}

/// `entries` at the top of WebKit's `menu`, a separator under them; `open`
/// gets the target picked.
pub(super) fn prepend(menu: &ContextMenu, entries: Vec<Entry>, open: &Rc<dyn Fn(LinkTarget)>) {
    if entries.is_empty() {
        return;
    }
    menu.prepend(&ContextMenuItem::new_separator());
    let items: Vec<ContextMenuItem> = entries
        .into_iter()
        .enumerate()
        .map(|(i, entry)| match entry {
            Entry::Item(label, target) => item(&format!("vwb-link-{i}"), &label, target, open),
            Entry::Submenu(label, each) => {
                let submenu = ContextMenu::new();
                for (j, (name, target)) in each.into_iter().enumerate() {
                    submenu.append(&item(&format!("vwb-link-{i}-{j}"), &name, target, open));
                }
                ContextMenuItem::with_submenu(&label, &submenu)
            }
        })
        .collect();
    for item in items.iter().rev() {
        menu.prepend(item);
    }
}

/// A menu item whose action opens the link at `target`.
fn item(
    name: &str,
    label: &str,
    target: LinkTarget,
    open: &Rc<dyn Fn(LinkTarget)>,
) -> ContextMenuItem {
    let action = gio::SimpleAction::new(name, None);
    let open = Rc::clone(open);
    action.connect_activate(move |_, _| open(target.clone()));
    ContextMenuItem::from_gaction(&action, label, None)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ui::Proxy;

    fn work() -> Vec<Container> {
        vec![Container {
            key: "work".to_string(),
            name: "Work".to_string(),
            colour: "#e5484d".to_string(),
            proxy: Proxy::System,
        }]
    }

    #[test]
    fn only_a_web_link_gets_items() {
        assert!(entries(None, &work(), false).is_empty());
        assert!(entries(Some("javascript:void(0)"), &work(), false).is_empty());
        assert!(entries(Some("mailto:a@b.test"), &work(), false).is_empty());
        assert!(entries(Some("vwb:history"), &work(), false).is_empty());
        assert!(!entries(Some("https://site.test/a"), &work(), false).is_empty());
        assert!(!entries(Some("HTTP://site.test/a"), &[], false).is_empty());
    }

    #[test]
    fn a_link_offers_a_child_tab_each_container_and_a_private_window() {
        assert_eq!(
            entries(Some("https://site.test/a"), &work(), false),
            vec![
                Entry::Item("Open Link in Child Tab".to_string(), LinkTarget::Child),
                Entry::Submenu(
                    "Open Link in Container".to_string(),
                    vec![
                        ("Default".to_string(), LinkTarget::Container(String::new())),
                        (
                            "Work".to_string(),
                            LinkTarget::Container("work".to_string())
                        ),
                    ]
                ),
                Entry::Item(
                    "Open Link in Private Window".to_string(),
                    LinkTarget::Private
                ),
            ]
        );
    }

    #[test]
    fn no_container_submenu_without_containers_or_in_a_private_window() {
        let plain = vec![
            Entry::Item("Open Link in Child Tab".to_string(), LinkTarget::Child),
            Entry::Item(
                "Open Link in Private Window".to_string(),
                LinkTarget::Private,
            ),
        ];
        assert_eq!(entries(Some("https://site.test/a"), &[], false), plain);
        assert_eq!(entries(Some("https://site.test/a"), &work(), true), plain);
    }

    #[test]
    fn only_a_middle_clicked_web_link_opens_a_child() {
        assert_eq!(
            middle_click(2, true, "https://site.test/a"),
            Some("https://site.test/a".to_string())
        );
        assert_eq!(middle_click(1, true, "https://site.test/a"), None);
        assert_eq!(middle_click(2, false, "https://site.test/a"), None);
        assert_eq!(middle_click(2, true, "javascript:go()"), None);
    }
}
