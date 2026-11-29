//! Link hints: the mode is the program's (hints.vlt); the edge runs the
//! bundled hints.js in its own script world and routes the keys.
//!
//! F / Shift+F are page-first shortcuts (a text field keeps its letters).
//! From the shortcut until EndHints, `Shared.hinting` names the tab, and a
//! capture-phase key controller on the window, ahead of the shortcut
//! controllers, takes every key before the page: each goes to the program
//! as HintKey and none to the page (GTK's key controller also swallows the
//! release of a press it took).

use std::rc::Rc;

use gtk::glib;
use gtk4 as gtk;
use webkit6::WebView;
use webkit6::prelude::*;

use super::Shared;
use crate::ui::{TabId, UiEvent};

/// The script world the hints run in: the page's own scripts cannot see it.
pub(super) const WORLD: &str = "vwebbrowser-hints";

/// The hint script, in the binary: never fetched.
const SCRIPT: &str = include_str!("../hints.js");

fn run(
    view: &WebView,
    call: &str,
    done: impl FnOnce(Result<webkit6::javascriptcore::Value, glib::Error>) + 'static,
) {
    view.evaluate_javascript(
        &format!("{SCRIPT};\n{call}"),
        Some(WORLD),
        None,
        None::<&gtk::gio::Cancellable>,
        done,
    );
}

/// A hint call's failure, on stderr (the page stays as it was).
fn reported(answer: Result<webkit6::javascriptcore::Value, glib::Error>) {
    if let Err(e) = answer {
        eprintln!("vwebbrowser: link hints: {e}");
    }
}

/// `s` as a JavaScript string literal.
pub(super) fn js_string(s: &str) -> String {
    let mut out = String::from("\"");
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            c if c.is_ascii_alphanumeric() || c == ' ' => out.push(c),
            c => out.push_str(&format!("\\u{{{:x}}}", u32::from(c))),
        }
    }
    out.push('"');
    out
}

/// F (`child` false) or Shift+F: the selected tab's hints start, and its
/// keys are ours from now on.
pub(super) fn start(s: &Shared, child: bool) -> bool {
    let Some(tab) = s.selected.get() else {
        return false;
    };
    s.hinting.set(Some(tab));
    s.outbox.emit(UiEvent::HintsRequested { tab, child });
    true
}

/// FindHints: the page's visible links (none when it cannot be asked).
pub(super) fn find(s: &Shared, view: Option<&WebView>, tab: TabId) {
    let outbox = s.outbox.clone();
    let Some(view) = view else {
        outbox.emit(UiEvent::HintsFound {
            tab,
            links: Vec::new(),
        });
        return;
    };
    run(view, "vwbHints.find()", move |answer| {
        let links = answer
            .inspect_err(|e| eprintln!("vwebbrowser: link hints: {e}"))
            .ok()
            .filter(|v| v.is_string())
            .map(|v| links_of(&v.to_str()))
            .unwrap_or_default();
        outbox.emit(UiEvent::HintsFound { tab, links });
    });
}

/// The addresses find() answers, one per line.
pub(super) fn links_of(text: &str) -> Vec<String> {
    text.lines()
        .filter(|l| !l.is_empty())
        .map(String::from)
        .collect()
}

/// ShowHints: the labels, narrowed to `typed`.
pub(super) fn show(s: &Shared, view: Option<&WebView>, tab: TabId, labels: &[String], typed: &str) {
    s.hinting.set(Some(tab));
    if let Some(view) = view {
        let list: Vec<String> = labels.iter().map(|l| js_string(l)).collect();
        let call = format!("vwbHints.show([{}], {})", list.join(","), js_string(typed));
        run(view, &call, reported);
    }
}

/// EndHints: the labels go (link `click` clicked first), the keys go back
/// to the page.
pub(super) fn end(s: &Shared, view: Option<&WebView>, tab: TabId, click: Option<usize>) {
    if s.hinting.get() == Some(tab) {
        s.hinting.set(None);
    }
    if let Some(view) = view {
        let i = click.map_or_else(|| "-1".to_string(), |i| i.to_string());
        run(view, &format!("vwbHints.end({i})"), reported);
    }
}

/// A modifier on its own: no key for the hints (and not the page's).
fn is_modifier(name: &str) -> bool {
    [
        "Shift",
        "Control",
        "Alt",
        "Super",
        "Meta",
        "Hyper",
        "ISO_Level",
        "Caps_Lock",
        "Num_Lock",
    ]
    .iter()
    .any(|m| name.starts_with(m))
}

/// The key the program hears: its GDK name, or "Escape" for a chord with
/// Ctrl or Alt (it cancels the hints).
pub(super) fn key_name(name: &str, state: gtk::gdk::ModifierType) -> String {
    if state.intersects(gtk::gdk::ModifierType::CONTROL_MASK | gtk::gdk::ModifierType::ALT_MASK) {
        "Escape".to_string()
    } else {
        name.to_string()
    }
}

/// The window's key controller for hint mode; added before the shortcuts.
pub(super) fn keys(window: &gtk::ApplicationWindow, shared: &Rc<Shared>) {
    let keys = gtk::EventControllerKey::new();
    keys.set_propagation_phase(gtk::PropagationPhase::Capture);
    let s = Rc::clone(shared);
    keys.connect_key_pressed(move |_, key, _, state| {
        let Some(tab) = s.hinting.get() else {
            return glib::Propagation::Proceed;
        };
        let name = key.name().map(|n| n.to_string()).unwrap_or_default();
        if !is_modifier(&name) {
            s.outbox.emit(UiEvent::HintKey {
                tab,
                key: key_name(&name, state),
            });
        }
        glib::Propagation::Stop
    });
    window.add_controller(keys);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn strings_are_quoted_for_javascript() {
        assert_eq!(js_string("sa"), "\"sa\"");
        assert_eq!(js_string("a\"b\\c</"), "\"a\\\"b\\\\c\\u{3c}\\u{2f}\"");
    }

    #[test]
    fn find_answers_one_address_per_line() {
        assert_eq!(
            links_of("https://a.test/\n\nhttps://b.test/x"),
            vec![
                "https://a.test/".to_string(),
                "https://b.test/x".to_string()
            ]
        );
        assert!(links_of("").is_empty());
    }

    #[test]
    fn modifiers_are_no_keys_and_chords_cancel() {
        assert!(
            is_modifier("Shift_L") && is_modifier("Control_R") && is_modifier("ISO_Level3_Shift")
        );
        assert!(!is_modifier("s") && !is_modifier("Escape"));
        assert_eq!(key_name("s", gtk::gdk::ModifierType::SHIFT_MASK), "s");
        assert_eq!(
            key_name("w", gtk::gdk::ModifierType::CONTROL_MASK),
            "Escape"
        );
    }

    #[test]
    fn the_script_is_bundled_and_fetches_nothing() {
        assert!(SCRIPT.contains("globalThis.vwbHints"));
        for word in ["fetch(", "XMLHttpRequest", "import(", "src =", "WebSocket"] {
            assert!(!SCRIPT.contains(word), "hints.js uses {word}");
        }
    }
}
