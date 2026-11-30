//! Reader view: the program decides (reader.vlt); the edge runs the bundled
//! Readability.js in its own script world and shows the toolbar button.
//!
//! When a main-frame http(s) load finishes, `check` asks Readability's
//! isProbablyReaderable and sends UiEvent::Readerable; the program answers
//! SetReaderable, kept per tab in `Readers` (the button shows for the
//! selected tab). A committed load clears its tab. FetchArticle runs
//! Readability on a copy of the page and answers ArticleFetched with the
//! article as a tree of plain data (never HTML: reader.vlt sanitises it).
//!
//! Each call is one evaluate_javascript with the library in front: globals
//! do not survive between calls in a named world (#497), and nothing is
//! fetched (the scripts are in the binary).

use std::cell::RefCell;
use std::collections::HashSet;
use std::rc::Rc;

use gtk::glib;
use gtk4 as gtk;
use serde_json::Value;
use webkit6::WebView;
use webkit6::prelude::*;

use super::Shared;
use super::view::Tag;
use crate::ui::{Article, ArticleNode, TabId, UiEvent};

/// The script world Readability runs in: the page's own scripts cannot see it.
pub(super) const WORLD: &str = "vwebbrowser-reader";

/// Mozilla Readability.js 0.6.0 (Apache-2.0), pinned and checksummed
/// (default.assay.nix): the extractor, and its readerable check.
const READABILITY: &str = include_str!("../readability/Readability.js");
const READERABLE: &str = include_str!("../readability/Readability-readerable.js");
/// The calls the edge makes (vwbReaderable, vwbArticle).
const GLUE: &str = include_str!("../reader.js");

/// The tooltip of the toolbar button.
const TIP: &str = "Reader view (Ctrl+Alt+R)";

/// Which tabs show a readerable page.
#[derive(Default)]
pub(super) struct Readers(RefCell<HashSet<TabId>>);

impl Readers {
    pub(super) fn set(&self, tab: TabId, on: bool) {
        let mut readers = self.0.borrow_mut();
        if on {
            readers.insert(tab);
        } else {
            readers.remove(&tab);
        }
    }

    pub(super) fn is_on(&self, tab: TabId) -> bool {
        self.0.borrow().contains(&tab)
    }
}

/// The toolbar's reader button, hidden until a page is readerable.
pub(super) fn button() -> gtk::Button {
    gtk::Button::builder()
        .icon_name("x-office-document-symbolic")
        .tooltip_text(TIP)
        .visible(false)
        .build()
}

/// SetReaderable (and a commit's clearing): the tab's flag, and the button
/// while that tab is selected.
pub(super) fn set(shared: &Shared, tab: TabId, on: bool) {
    shared.readers.set(tab, on);
    if shared.selected.get() == Some(tab)
        && let Some(w) = shared.widgets.get()
    {
        w.reader.set_visible(on);
    }
}

/// Whether Readability runs on `uri`: web pages only (never vwb: pages,
/// files or about:).
fn checked(uri: &str) -> bool {
    matches!(
        crate::pages::scheme_of(uri).as_deref(),
        Some("http") | Some("https")
    )
}

fn run(
    view: &WebView,
    library: &str,
    call: &str,
    done: impl FnOnce(Result<webkit6::javascriptcore::Value, glib::Error>) + 'static,
) {
    view.evaluate_javascript(
        &format!("{library};\n{GLUE};\n{call}"),
        Some(WORLD),
        None,
        None::<&gtk::gio::Cancellable>,
        done,
    );
}

/// A finished main-frame load: ask whether `uri` has an article.
pub(super) fn check(tag: &Tag, shared: &Rc<Shared>, view: &WebView, uri: &str) {
    if !checked(uri) {
        return;
    }
    let (t, s, uri) = (tag.clone(), Rc::clone(shared), uri.to_string());
    run(view, READERABLE, "vwbReaderable()", move |answer| {
        let on = answer
            .inspect_err(|e| eprintln!("vwebbrowser: reader view: {e}"))
            .is_ok_and(|v| v.is_boolean() && v.to_boolean());
        t.emit(&s, move |tab| UiEvent::Readerable { tab, uri, on });
    });
}

/// FetchArticle: the tab's article, answered as ArticleFetched.
pub(super) fn fetch_article(shared: &Rc<Shared>, view: Option<WebView>, request: u64) {
    let outbox = shared.outbox.clone();
    let uri = view
        .as_ref()
        .and_then(|v| v.uri())
        .map(|u| u.to_string())
        .unwrap_or_default();
    let Some(view) = view.filter(|_| checked(&uri)) else {
        outbox.emit(UiEvent::ArticleFetched {
            request,
            uri,
            article: None,
        });
        return;
    };
    run(&view, READABILITY, "vwbArticle()", move |answer| {
        let article = answer
            .inspect_err(|e| eprintln!("vwebbrowser: reader view: {e}"))
            .ok()
            .filter(|v| v.is_string())
            .and_then(|v| article_of(&v.to_str()));
        outbox.emit(UiEvent::ArticleFetched {
            request,
            uri,
            article,
        });
    });
}

/// vwbArticle's JSON as an Article (None: no article, or not the shape).
pub(super) fn article_of(json: &str) -> Option<Article> {
    let v: Value = serde_json::from_str(json).ok()?;
    let field = |name: &str| {
        v.get(name)
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_string()
    };
    Some(Article {
        title: field("title"),
        byline: field("byline"),
        site: field("site"),
        content: node_of(v.get("content")?)?,
    })
}

/// One node of the tree: a string is a text, [tag, attrs, kids] an element.
fn node_of(v: &Value) -> Option<ArticleNode> {
    match v {
        Value::String(s) => Some(ArticleNode::Text(s.clone())),
        Value::Array(parts) => {
            let [tag, attrs, kids] = parts.as_slice() else {
                return None;
            };
            let attrs = attrs
                .as_array()?
                .iter()
                .filter_map(|a| {
                    let pair = a.as_array()?;
                    Some((
                        pair.first()?.as_str()?.to_string(),
                        pair.get(1)?.as_str()?.to_string(),
                    ))
                })
                .collect();
            Some(ArticleNode::Element {
                tag: tag.as_str()?.to_string(),
                attrs,
                kids: kids.as_array()?.iter().filter_map(node_of).collect(),
            })
        }
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_article_json_becomes_a_tree() {
        let json = r#"{"title":"T","byline":"B","site":"S","content":["div",[["class","x"]],["hi",["p",[],["there"]],7]]}"#;
        let a = article_of(json).expect("an article");
        assert_eq!(
            (a.title.as_str(), a.byline.as_str(), a.site.as_str()),
            ("T", "B", "S")
        );
        assert_eq!(
            a.content,
            ArticleNode::Element {
                tag: "div".into(),
                attrs: vec![("class".into(), "x".into())],
                kids: vec![
                    ArticleNode::Text("hi".into()),
                    ArticleNode::Element {
                        tag: "p".into(),
                        attrs: vec![],
                        kids: vec![ArticleNode::Text("there".into())],
                    },
                ],
            }
        );
    }

    #[test]
    fn no_article_or_another_shape_is_none() {
        assert_eq!(article_of("null"), None);
        assert_eq!(article_of("not json"), None);
        assert_eq!(article_of(r#"{"title":"T"}"#), None);
        assert_eq!(article_of(r#"{"content":["div",[]]}"#), None);
    }

    #[test]
    fn only_web_pages_are_checked() {
        assert!(checked("https://site.test/a"));
        assert!(checked("http://site.test/a"));
        assert!(!checked("vwb:reader?tab=1"));
        assert!(!checked("file:///tmp/a.html"));
        assert!(!checked("about:blank"));
    }

    #[test]
    fn the_scripts_are_bundled() {
        assert!(READABILITY.contains("function Readability(doc, options)"));
        assert!(READERABLE.contains("function isProbablyReaderable(doc, options = {})"));
        assert!(GLUE.contains("function vwbArticle()"));
    }
}
