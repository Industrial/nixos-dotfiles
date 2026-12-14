//! Security keys on the GTK side (`src/webauthn.vlt` decides; tabs.vlt runs
//! the ceremony).
//!
//! - [`wire`]: every view's content manager gets the script message handler,
//!   registered in the script world `webauthn::WORLD` and no other. That
//!   world is the browser's own: no page script and no frame can see the
//!   handler, and the one script there is the relay
//!   (`src/webauthn-relay.js`, top frame only), which the program injects
//!   like any other content. The relay's message says what origin its
//!   document has. WebKitGTK's signal carries the message and a reply,
//!   never the frame or its origin, and a view's `uri` already names the
//!   page a navigation is going to while the page before it still runs: so
//!   the address a request is for is the one the view COMMITTED last
//!   ([`committed`]), and the request is passed on only when the relay's
//!   document has that address's origin (`webauthn::admitted`). Anything
//!   else (a page the view has left, a sandboxed document) is refused here
//!   and reported as `WebauthnForeign`. The request is held under an
//!   edge-local nonce until the program's `AnswerWebauthn` ([`answer`]).
//! - [`ask`] / [`end`]: the security-key dialog. The PIN typed goes to the
//!   program as a `ui::Secret` (never printed, wiped when dropped) and from
//!   there to the key, nowhere else.

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::rc::Rc;

use gtk::glib;
use gtk4 as gtk;
use webkit6::prelude::*;
use webkit6::{ScriptMessageReply, UserContentManager, WebView, javascriptcore};

use super::Shared;
use super::view::Tag;
use crate::ui::{Secret, TabId, UiEvent};
use crate::webauthn;

/// The address of the page a view committed last (None: none yet).
type Committed = Rc<RefCell<Option<String>>>;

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
    views: RefCell<HashMap<UserContentManager, Committed>>,
    held: RefCell<HashMap<u64, Held>>,
    dialogs: RefCell<HashMap<u64, Dialog>>,
}

/// `view` committed a page at `uri`.
pub(super) fn committed(shared: &Shared, view: &WebView, uri: &str) {
    let Some(manager) = view.user_content_manager() else {
        return;
    };
    let at = shared.keys.views.borrow().get(&manager).cloned();
    if let Some(at) = at {
        *at.borrow_mut() = Some(uri.to_string());
    }
}

/// The view's handler, in the browser's own script world.
pub(super) fn wire(view: &WebView, tag: &Tag, shared: &Rc<Shared>) {
    let Some(manager) = view.user_content_manager() else {
        return;
    };
    if !manager
        .register_script_message_handler_with_reply(webauthn::HANDLER, Some(webauthn::WORLD))
    {
        return;
    }
    let at = Committed::default();
    shared
        .keys
        .views
        .borrow_mut()
        .insert(manager.clone(), Rc::clone(&at));

    let (t, s) = (tag.clone(), Rc::clone(shared));
    manager.connect_script_message_with_reply_received(
        Some(webauthn::HANDLER),
        move |_, value, reply| {
            let Some(context) = value.context() else {
                return false;
            };
            let refuse = || {
                let refusal = webauthn::refusal_json(webauthn::DomError::NotAllowed);
                reply.return_value(&javascriptcore::Value::new_string(&context, Some(&refusal)));
            };
            // A view that is no tab (yet) has nobody to ask.
            let Some(id) = t.id() else {
                refuse();
                return true;
            };
            let home = s.home(id);
            let message = if value.is_string() {
                value.to_str().to_string()
            } else {
                String::new()
            };
            let uri = at.borrow().clone();
            match webauthn::admitted(uri.as_deref(), &message).zip(uri) {
                Some((request, uri)) => {
                    let nonce = home.next_nonce();
                    home.keys.held.borrow_mut().insert(
                        nonce,
                        Held {
                            reply: reply.clone(),
                            context,
                        },
                    );
                    home.outbox.emit(UiEvent::WebauthnRequested {
                        tab: id,
                        nonce,
                        uri,
                        request,
                    });
                }
                None => {
                    refuse();
                    home.outbox.emit(UiEvent::WebauthnForeign(id));
                }
            }
            true
        },
    );

    // The view is gone: so is what is kept for it.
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
