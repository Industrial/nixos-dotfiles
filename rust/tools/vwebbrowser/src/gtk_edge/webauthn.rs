//! Security keys on the GTK side (`src/webauthn.vlt` decides; tabs.vlt runs
//! the ceremony).
//!
//! - [`wire`]: every view's content manager gets the script message handler
//!   and the page shim (`src/webauthn.js`). The shim's request is held here
//!   under an edge-local nonce until the program's `AnswerWebauthn`
//!   ([`answer`]).
//! - [`Tokens`]: which document a request comes from. WebKitGTK's signal
//!   carries the message and a reply, never the frame or its origin, and a
//!   view's `uri` already names the page a navigation is going to before
//!   that page has replaced the one still running. So each navigation gets
//!   its own shim token ([`rotate`], as the navigation is decided, before
//!   the web process may go on), the tokens issued since the last commit
//!   belong to the document that commits ([`committed`]), and a request is
//!   passed on only when it carries a token of the document the view
//!   committed last. The program gets that committed address, never the
//!   page's word for it. Anything else (a frame posting to the handler
//!   itself, a page the view has left) is refused here and reported as
//!   `WebauthnForeign`. It fails closed: a document that got an older token
//!   (a page brought back from the page cache by Back, or a web process
//!   that had not seen the new script yet) is refused until it is reloaded,
//!   and no ordering of messages can pass one page's request off as
//!   another's.
//! - [`ask`] / [`end`]: the security-key dialog. The PIN typed goes to the
//!   program as a `ui::Secret` (never printed, wiped when dropped) and from
//!   there to the key, nowhere else.

use std::cell::{Cell, RefCell};
use std::collections::{HashMap, VecDeque};
use std::rc::Rc;

use gtk::glib;
use gtk4 as gtk;
use webkit6::prelude::*;
use webkit6::{
    ScriptMessageReply, UserContentInjectedFrames, UserContentManager, UserScript,
    UserScriptInjectionTime, WebView, javascriptcore,
};

use super::Shared;
use super::view::Tag;
use crate::ui::{Secret, TabId, UiEvent};
use crate::webauthn;

/// Tokens issued and not yet committed, at most (a page's frames navigate
/// without the page committing; the oldest is dropped first).
const PENDING_CAP: usize = 64;

/// One view's shim tokens: those issued for the navigation under way, those
/// of the document the view committed last, and that document's address
/// (None: not a web page).
#[derive(Default)]
pub(super) struct Tokens {
    pending: VecDeque<String>,
    live: Vec<String>,
    current: Option<String>,
}

impl Tokens {
    /// `token` is the one new documents get from now on.
    pub(super) fn issue(&mut self, token: String) {
        if self.pending.len() == PENDING_CAP {
            self.pending.pop_front();
        }
        self.pending.push_back(token);
    }

    /// A page committed at `uri`: the tokens issued since the last commit
    /// are its document's (one of them is in it, the others in none), and
    /// the document before it has none any more.
    pub(super) fn committed(&mut self, uri: &str) {
        self.live = self.pending.drain(..).collect();
        self.current = webauthn::web_origin(uri).map(|_| uri.to_string());
    }

    /// The committed address a request carrying `token` is from, when it is
    /// from the document the view committed last.
    pub(super) fn admitted(&self, token: &str) -> Option<String> {
        let uri = self.current.as_ref()?;
        self.live.iter().any(|t| t == token).then(|| uri.clone())
    }
}

/// One view's: its tokens and the shim script now in its content manager.
#[derive(Default)]
struct ViewKeys {
    tokens: RefCell<Tokens>,
    shim: RefCell<Option<UserScript>>,
}

/// A page's request waiting for the program: the reply, and the context its
/// value is made in.
struct Held {
    reply: ScriptMessageReply,
    context: javascriptcore::Context,
}

/// A ceremony's dialog and the widgets an update changes.
struct Dialog {
    window: gtk::Window,
    text: gtk::Label,
    pin: gtk::PasswordEntry,
    proceed: gtk::Button,
    accounts: gtk::Box,
    cancel: gtk::Button,
    /// Set while the edge closes it itself, so that is not the user's Cancel.
    ending: Rc<Cell<bool>>,
}

/// What every window shares for security keys.
#[derive(Default)]
pub(super) struct Keys {
    views: RefCell<HashMap<UserContentManager, Rc<ViewKeys>>>,
    held: RefCell<HashMap<u64, Held>>,
    dialogs: RefCell<HashMap<u64, Dialog>>,
}

fn script(token: &str) -> UserScript {
    UserScript::new(
        &webauthn::shim(token),
        UserContentInjectedFrames::TopFrame,
        UserScriptInjectionTime::Start,
        &webauthn::pages()
            .iter()
            .map(String::as_str)
            .collect::<Vec<_>>(),
        &[],
    )
}

/// A new token for `manager`'s view: the shim in the manager carries it from
/// now on (the script before it is taken out).
fn issued(keys: &ViewKeys, manager: &UserContentManager) {
    let token = webauthn::fresh_token();
    let shim = script(&token);
    keys.tokens.borrow_mut().issue(token);
    if let Some(old) = keys.shim.borrow_mut().replace(shim.clone()) {
        manager.remove_script(&old);
    }
    manager.add_script(&shim);
}

/// After the injected content was rebuilt (`injection::apply` removes every
/// script): the view's shim goes back in, as it was.
pub(super) fn reapply(shared: &Shared, manager: &UserContentManager) {
    let keys = shared.keys.views.borrow().get(manager).cloned();
    if let Some(shim) = keys.and_then(|k| k.shim.borrow().clone()) {
        manager.add_script(&shim);
    }
}

/// A navigation of `view` (its page's or a frame's: WebKitGTK does not say
/// which) is being decided: documents made from here on get a new token.
/// Called before the decision is answered, so the web process has the new
/// script before it goes on.
pub(super) fn rotate(shared: &Shared, view: &WebView) {
    let Some(manager) = view.user_content_manager() else {
        return;
    };
    let keys = shared.keys.views.borrow().get(&manager).cloned();
    if let Some(keys) = keys {
        issued(&keys, &manager);
    }
}

/// `view` committed a page at `uri`.
pub(super) fn committed(shared: &Shared, view: &WebView, uri: &str) {
    let Some(manager) = view.user_content_manager() else {
        return;
    };
    let keys = shared.keys.views.borrow().get(&manager).cloned();
    if let Some(keys) = keys {
        keys.tokens.borrow_mut().committed(uri);
    }
}

/// The view's handler and its first shim.
pub(super) fn wire(view: &WebView, tag: &Tag, shared: &Rc<Shared>) {
    let Some(manager) = view.user_content_manager() else {
        return;
    };
    if !manager.register_script_message_handler_with_reply(webauthn::HANDLER, None) {
        return;
    }
    let keys = Rc::new(ViewKeys::default());
    issued(&keys, &manager);
    shared
        .keys
        .views
        .borrow_mut()
        .insert(manager.clone(), Rc::clone(&keys));

    let (t, s) = (tag.clone(), Rc::clone(shared));
    manager.connect_script_message_with_reply_received(
        Some(webauthn::HANDLER),
        move |_, value, reply| {
            let Some(context) = value.context() else {
                return false;
            };
            let text = if value.is_string() {
                value.to_str().to_string()
            } else {
                String::new()
            };
            let (token, body) = text.split_once('\n').unwrap_or(("", ""));
            let from = keys.tokens.borrow().admitted(token);
            let home = t.id().map_or_else(|| Rc::clone(&s), |id| s.home(id));
            match from {
                Some(uri) if body.len() <= webauthn::REQUEST_CAP => {
                    let nonce = home.next_nonce();
                    home.keys.held.borrow_mut().insert(
                        nonce,
                        Held {
                            reply: reply.clone(),
                            context,
                        },
                    );
                    let request = body.to_string();
                    t.emit(&home, move |tab| UiEvent::WebauthnRequested {
                        tab,
                        nonce,
                        uri,
                        request,
                    });
                }
                _ => {
                    let refusal = webauthn::refusal_json(webauthn::DomError::NotAllowed);
                    reply
                        .return_value(&javascriptcore::Value::new_string(&context, Some(&refusal)));
                    t.emit(&home, |tab| UiEvent::WebauthnForeign(tab));
                }
            }
            true
        },
    );

    // The view is gone: so are its tokens.
    let (s, m) = (Rc::clone(shared), manager.clone());
    view.connect_destroy(move |_| {
        s.keys.views.borrow_mut().remove(&m);
    });
}

/// The program's `AnswerWebauthn`: the page's request `nonce` gets `body`.
/// Once: a later answer finds nothing.
pub(super) fn answer(shared: &Shared, nonce: u64, body: &str) {
    if let Some(held) = shared.keys.held.borrow_mut().remove(&nonce) {
        held.reply.return_value(&javascriptcore::Value::new_string(
            &held.context,
            Some(body),
        ));
    }
}

/// The program's `AskSecurityKey`: the ceremony's dialog over `parent`, made
/// or brought up to date. With `pin`, a PIN field (Enter or Continue sends
/// it); with `accounts`, a button for each. Cancel, Escape or closing it is
/// `SecurityKeyCancelled`.
#[allow(clippy::too_many_arguments)]
pub(super) fn ask(
    shared: &Rc<Shared>,
    parent: &impl IsA<gtk::Window>,
    tab: TabId,
    nonce: u64,
    title: &str,
    message: &str,
    pin: bool,
    accounts: &[String],
) {
    if !shared.keys.dialogs.borrow().contains_key(&nonce) {
        let made = dialog(shared, parent, tab, nonce, title);
        shared.keys.dialogs.borrow_mut().insert(nonce, made);
    }
    let dialogs = shared.keys.dialogs.borrow();
    let Some(d) = dialogs.get(&nonce) else {
        return;
    };
    d.window.set_title(Some(title));
    d.text.set_label(message);
    d.pin.set_text("");
    d.pin.set_visible(pin);
    d.pin.set_sensitive(true);
    d.proceed.set_visible(pin);
    d.proceed.set_sensitive(true);
    while let Some(child) = d.accounts.first_child() {
        d.accounts.remove(&child);
    }
    for (index, name) in accounts.iter().enumerate() {
        let button = gtk::Button::with_label(name);
        let s = Rc::clone(shared);
        button.connect_clicked(move |_| {
            s.outbox
                .emit(UiEvent::SecurityKeyAccount { tab, nonce, index });
        });
        d.accounts.append(&button);
    }
    d.accounts.set_visible(!accounts.is_empty());
    d.window.present();
    if pin {
        d.pin.grab_focus();
    } else {
        d.cancel.grab_focus();
    }
}

fn dialog(
    shared: &Rc<Shared>,
    parent: &impl IsA<gtk::Window>,
    tab: TabId,
    nonce: u64,
    title: &str,
) -> Dialog {
    let window = gtk::Window::builder()
        .title(title)
        .modal(true)
        .transient_for(parent)
        .resizable(false)
        .default_width(400)
        .build();
    let text = gtk::Label::builder()
        .wrap(true)
        .xalign(0.0)
        .max_width_chars(50)
        .build();
    let pin = gtk::PasswordEntry::builder()
        .placeholder_text("PIN")
        .show_peek_icon(true)
        .build();
    let accounts = gtk::Box::new(gtk::Orientation::Vertical, 6);
    let cancel = gtk::Button::with_label("Cancel");
    let proceed = gtk::Button::with_label("Continue");
    proceed.add_css_class("suggested-action");
    let buttons = gtk::Box::new(gtk::Orientation::Horizontal, 6);
    buttons.set_halign(gtk::Align::End);
    buttons.append(&cancel);
    buttons.append(&proceed);
    let content = gtk::Box::builder()
        .orientation(gtk::Orientation::Vertical)
        .spacing(12)
        .margin_top(18)
        .margin_bottom(18)
        .margin_start(18)
        .margin_end(18)
        .build();
    content.append(&text);
    content.append(&pin);
    content.append(&accounts);
    content.append(&buttons);
    window.set_child(Some(&content));

    // The PIN leaves the field as it is sent; the field waits for the key.
    let (s, p, b) = (Rc::clone(shared), pin.clone(), proceed.clone());
    proceed.connect_clicked(move |_| {
        let typed = p.text().to_string();
        if typed.is_empty() {
            return;
        }
        p.set_text("");
        p.set_sensitive(false);
        b.set_sensitive(false);
        s.outbox.emit(UiEvent::SecurityKeyPin {
            tab,
            nonce,
            pin: Secret::new(typed),
        });
    });
    let b = proceed.clone();
    pin.connect_activate(move |_| b.emit_clicked());
    let w = window.clone();
    cancel.connect_clicked(move |_| w.close());
    // Escape cancels, as in any dialog.
    let escape = gtk::EventControllerKey::new();
    let w = window.clone();
    escape.connect_key_pressed(move |_, key, _, _| {
        if key == gtk::gdk::Key::Escape {
            w.close();
            glib::Propagation::Stop
        } else {
            glib::Propagation::Proceed
        }
    });
    window.add_controller(escape);
    let ending = Rc::new(Cell::new(false));
    let (s, e) = (Rc::clone(shared), Rc::clone(&ending));
    window.connect_close_request(move |_| {
        if !e.get() {
            s.outbox.emit(UiEvent::SecurityKeyCancelled { tab, nonce });
        }
        glib::Propagation::Proceed
    });
    Dialog {
        window,
        text,
        pin,
        proceed,
        accounts,
        cancel,
        ending,
    }
}

/// The program's `EndSecurityKey`: the ceremony's dialog goes.
pub(super) fn end(shared: &Shared, nonce: u64) {
    let dialog = shared.keys.dialogs.borrow_mut().remove(&nonce);
    if let Some(d) = dialog {
        d.ending.set(true);
        d.window.close();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tokens(issued: &[&str], uri: &str) -> Tokens {
        let mut t = Tokens::default();
        for token in issued {
            t.issue((*token).to_string());
        }
        t.committed(uri);
        t
    }

    #[test]
    fn a_token_is_its_documents_once_that_page_has_committed() {
        let mut t = Tokens::default();
        t.issue("a".into());
        // The page has not replaced the one before it yet.
        assert_eq!(t.admitted("a"), None);
        t.committed("https://site.test/login");
        assert_eq!(t.admitted("a").as_deref(), Some("https://site.test/login"));
        assert_eq!(t.admitted("guess"), None);
        assert_eq!(t.admitted(""), None);
    }

    #[test]
    fn a_page_the_view_has_left_is_refused_whatever_the_view_shows_now() {
        // evil.test started a load of bank.test and posts as it commits.
        let mut t = tokens(&["evil"], "https://evil.test/");
        t.issue("bank".into());
        assert_eq!(t.admitted("evil").as_deref(), Some("https://evil.test/"));
        t.committed("https://bank.test/login");
        assert_eq!(t.admitted("evil"), None);
        assert_eq!(
            t.admitted("bank").as_deref(),
            Some("https://bank.test/login")
        );
    }

    #[test]
    fn a_load_that_never_commits_leaves_the_page_its_token() {
        // A download, a 204, a cancelled load: the page stays.
        let mut t = tokens(&["page"], "https://site.test/");
        t.issue("download".into());
        assert_eq!(t.admitted("page").as_deref(), Some("https://site.test/"));
        assert_eq!(t.admitted("download"), None);
    }

    #[test]
    fn every_token_issued_before_a_commit_is_that_documents() {
        // Frame navigations and a superseded load issued tokens meanwhile.
        let t = tokens(&["a", "b", "c"], "https://site.test/");
        for token in ["a", "b", "c"] {
            assert_eq!(t.admitted(token).as_deref(), Some("https://site.test/"));
        }
    }

    #[test]
    fn only_the_document_committed_last_is_admitted_even_on_the_same_origin() {
        // A page that came from the site and returns to it cannot pass a late
        // request off as the new page's: its token went with its commit.
        let mut t = tokens(&["first"], "https://site.test/login");
        t.issue("second".into());
        t.committed("https://other.test/");
        assert_eq!(t.admitted("first"), None);
        t.issue("third".into());
        t.committed("https://site.test/login");
        assert_eq!(t.admitted("first"), None);
        assert_eq!(t.admitted("second"), None);
        assert_eq!(
            t.admitted("third").as_deref(),
            Some("https://site.test/login")
        );
    }

    #[test]
    fn a_commit_with_no_token_issued_for_it_admits_nothing() {
        // The document may hold an older token (the page cache, a script the
        // web process had not seen): refused until a load issues a new one.
        let mut t = tokens(&["first"], "https://site.test/a");
        t.committed("https://site.test/b");
        assert_eq!(t.admitted("first"), None);
    }

    #[test]
    fn a_page_with_no_web_origin_is_never_admitted() {
        for uri in ["file:///tmp/a.html", "vwb:settings", "about:blank", ""] {
            let t = tokens(&["a"], uri);
            assert_eq!(t.admitted("a"), None, "{uri}");
        }
    }

    #[test]
    fn tokens_issued_and_never_committed_are_forgotten_oldest_first() {
        let mut p = Tokens::default();
        for i in 0..(PENDING_CAP + 1) {
            p.issue(format!("p{i}"));
        }
        p.committed("https://site.test/");
        assert_eq!(p.admitted("p0"), None);
        assert!(p.admitted("p1").is_some());
    }
}
