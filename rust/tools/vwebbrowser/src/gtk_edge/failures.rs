//! Load failures, TLS errors and HTTP sign-in on the GTK side
//! (`src/errorpages.vlt` has the pages and the words; tabs.vlt decides).
//!
//! - [`load_failed`] / [`tls_failed`]: WebKit's own error page is suppressed
//!   and the failure goes to the program, which answers with
//!   `ShowErrorPage`; [`show`] puts it in place of the failed address
//!   (`load_alternate_html`), marked in the view's gate as generated, so its
//!   `vwb-action:error/…` links pass and nothing else on it does.
//! - [`allow`]: Proceed. The certificate of the view's last TLS failure is
//!   accepted for its host in the network session, which keeps it in memory
//!   only (never on disk): it is gone when the browser exits.
//! - [`authenticate`] / [`ask`]: HTTP basic and digest sign-in. A modal
//!   dialog; what is typed goes to WebKit for that one request with
//!   `CredentialPersistence::None`, and nowhere else (not to the program,
//!   not to the log).

use std::collections::HashMap;
use std::rc::Rc;

use gtk::{gio, glib};
use gtk4 as gtk;
use webkit6::prelude::*;
use webkit6::{
    AuthenticationRequest, AuthenticationScheme, Credential, CredentialPersistence, NetworkError,
    PolicyError, WebView,
};

use super::Shared;
use super::view::{self, Tag};
use crate::ui::{CertificateInfo, LoadProblem, TlsProblem, UiEvent};

/// A sign-in request waiting for the user, and its dialog once shown.
pub(super) struct Asking {
    request: AuthenticationRequest,
    dialog: Option<gtk::Window>,
}

/// Sign-in requests by edge-local key.
pub(super) type Auths = HashMap<u64, Asking>;

/// What a failed load was, or None when it is not a failure of the page: a
/// load superseded by another (a click mid-load, Stop: WebKit's own
/// Cancelled) or turned into a download.
///
/// A GIO cancellation is no one's Stop: WebKit's network side gave up on
/// the load (#532 saw it for a refused certificate on a first load). It is
/// `Interrupted`, which the program tries once more.
pub(super) fn problem_of(error: &glib::Error) -> Option<LoadProblem> {
    if error.matches(NetworkError::Cancelled)
        || error.matches(PolicyError::FrameLoadInterruptedByPolicyChange)
    {
        None
    } else if error.matches(gio::IOErrorEnum::Cancelled) {
        Some(LoadProblem::Interrupted)
    } else if error.matches(NetworkError::FileDoesNotExist) {
        Some(LoadProblem::NotFound)
    } else if error.matches(NetworkError::UnknownProtocol)
        || error.matches(PolicyError::CannotShowUri)
        || error.matches(PolicyError::CannotShowMimeType)
    {
        Some(LoadProblem::Unsupported)
    } else if error.matches(PolicyError::CannotUseRestrictedPort) {
        Some(LoadProblem::Blocked)
    } else {
        Some(LoadProblem::Unreachable)
    }
}

/// `load-failed`: true (WebKit shows nothing) when the program will answer
/// with an error page.
pub(super) fn load_failed(tag: &Tag, shared: &Shared, uri: &str, error: &glib::Error) -> bool {
    let Some(problem) = problem_of(error) else {
        return false;
    };
    let (uri, message) = (uri.to_string(), error.message().to_string());
    tag.emit(shared, move |tab| UiEvent::LoadFailed {
        tab,
        uri,
        problem,
        message,
    });
    true
}

/// The problems GIO found with a certificate, in a fixed order.
pub(super) fn problems_of(flags: gio::TlsCertificateFlags) -> Vec<TlsProblem> {
    use gio::TlsCertificateFlags as F;
    [
        (F::UNKNOWN_CA, TlsProblem::UnknownIssuer),
        (F::BAD_IDENTITY, TlsProblem::BadIdentity),
        (F::NOT_ACTIVATED, TlsProblem::NotActivated),
        (F::EXPIRED, TlsProblem::Expired),
        (F::REVOKED, TlsProblem::Revoked),
        (F::INSECURE, TlsProblem::Insecure),
        (F::GENERIC_ERROR, TlsProblem::Other),
    ]
    .into_iter()
    .filter(|(flag, _)| flags.contains(*flag))
    .map(|(_, problem)| problem)
    .collect()
}

/// A certificate property (GLib 2.70+), read by name so no newer binding
/// feature is needed; "" when GLib or the certificate does not say.
fn named(certificate: &gio::TlsCertificate, name: &str) -> String {
    if certificate.find_property(name).is_none() {
        return String::new();
    }
    certificate
        .property::<Option<String>>(name)
        .unwrap_or_default()
}

fn dated(certificate: &gio::TlsCertificate, name: &str) -> String {
    if certificate.find_property(name).is_none() {
        return String::new();
    }
    certificate
        .property::<Option<glib::DateTime>>(name)
        .and_then(|d| d.format("%Y-%m-%d").ok())
        .map(|d| d.to_string())
        .unwrap_or_default()
}

fn certificate_info(certificate: &gio::TlsCertificate) -> CertificateInfo {
    CertificateInfo {
        subject: named(certificate, "subject-name"),
        issuer: named(certificate, "issuer-name"),
        valid_from: dated(certificate, "not-valid-before"),
        valid_until: dated(certificate, "not-valid-after"),
    }
}

/// `load-failed-with-tls-errors`: the certificate is kept for a Proceed,
/// and the program answers with the TLS page.
pub(super) fn tls_failed(
    tag: &Tag,
    shared: &Shared,
    uri: &str,
    certificate: &gio::TlsCertificate,
    flags: gio::TlsCertificateFlags,
) -> bool {
    tag.tls_failed(certificate.clone(), uri.to_string());
    let (uri, certificate, problems) = (
        uri.to_string(),
        certificate_info(certificate),
        problems_of(flags),
    );
    tag.emit(shared, move |tab| UiEvent::TlsFailed {
        tab,
        uri,
        certificate,
        problems,
    });
    true
}

/// The program's `ShowErrorPage`: `html` in place of `uri`, unless the
/// view has started another load meanwhile (that load wins).
pub(super) fn show(shared: &Shared, view: &WebView, uri: &str, html: &str) {
    if view.is_loading() {
        return;
    }
    let tag = shared.tags.borrow().get(view).cloned();
    if let Some(tag) = tag {
        tag.gate(|g| g.generate(uri));
    }
    view.load_alternate_html(html, uri, None);
}

/// The program's `AllowCertificate`: the view's last TLS failure is
/// accepted for its host (in memory, this session only), and loads again.
pub(super) fn allow(shared: &Shared, view: &WebView) {
    let tag = shared.tags.borrow().get(view).cloned();
    let Some((certificate, uri)) = tag.and_then(|t| t.take_tls_failure()) else {
        return;
    };
    let host = crate::errorpages::host_of(&uri);
    if host.is_empty() {
        return;
    }
    if let Some(session) = view.network_session() {
        session.allow_tls_certificate_for_host(&certificate, &host);
    }
    shared
        .overridden
        .borrow_mut()
        .insert(host.to_ascii_lowercase());
    view::load(shared, view, &uri);
}

/// `authenticate`: HTTP basic and digest requests wait for the dialog (the
/// program words it); anything else (proxies, client certificates) is
/// left to WebKit.
pub(super) fn authenticate(
    tag: &Tag,
    shared: &Rc<Shared>,
    request: &AuthenticationRequest,
) -> bool {
    if request.is_for_proxy()
        || !matches!(
            request.scheme(),
            AuthenticationScheme::HttpBasic | AuthenticationScheme::HttpDigest
        )
    {
        return false;
    }
    // Nothing is offered to be kept.
    request.set_can_save_credentials(false);
    let key = shared.next_nonce();
    shared.auths.borrow_mut().insert(
        key,
        Asking {
            request: request.clone(),
            dialog: None,
        },
    );
    // WebKit gave up on it (the page went away): so does the dialog.
    let s = Rc::clone(shared);
    request.connect_cancelled(move |_| {
        let asking = s.auths.borrow_mut().remove(&key);
        if let Some(dialog) = asking.and_then(|a| a.dialog) {
            dialog.close();
        }
    });
    let host = request.host().map(|h| h.to_string()).unwrap_or_default();
    let realm = request.realm().map(|r| r.to_string()).unwrap_or_default();
    let retry = request.is_retry();
    let secure = request
        .security_origin()
        .and_then(|o| o.protocol())
        .is_some_and(|p| p == "https");
    tag.emit(shared, move |tab| UiEvent::AuthRequested {
        tab,
        key,
        host,
        realm,
        retry,
        secure,
    });
    true
}

/// The request `key` answered: with what was typed (for this request only,
/// never kept), or cancelled. Once: a later answer finds nothing.
fn answer(shared: &Shared, key: u64, typed: Option<(String, String)>) {
    let Some(asking) = shared.auths.borrow_mut().remove(&key) else {
        return;
    };
    match typed {
        Some((user, password)) => asking.request.authenticate(Some(&Credential::new(
            &user,
            &password,
            CredentialPersistence::None,
        ))),
        None => asking.request.cancel(),
    }
}

/// The program's `AskCredentials`: a modal sign-in dialog over the window.
/// Enter in the user name goes to the password, Enter there signs in;
/// Cancel or closing the dialog cancels the request.
pub(super) fn ask(
    shared: &Rc<Shared>,
    parent: &impl IsA<gtk::Window>,
    key: u64,
    title: &str,
    message: &str,
) {
    if !shared.auths.borrow().contains_key(&key) {
        return;
    }
    let dialog = gtk::Window::builder()
        .title(title)
        .modal(true)
        .transient_for(parent)
        .resizable(false)
        .default_width(380)
        .build();
    let text = gtk::Label::builder()
        .label(message)
        .wrap(true)
        .xalign(0.0)
        .max_width_chars(48)
        .build();
    let user = gtk::Entry::builder().placeholder_text("User name").build();
    let password = gtk::PasswordEntry::builder()
        .placeholder_text("Password")
        .show_peek_icon(true)
        .build();
    let cancel = gtk::Button::with_label("Cancel");
    let sign_in = gtk::Button::with_label("Sign in");
    sign_in.add_css_class("suggested-action");
    let buttons = gtk::Box::new(gtk::Orientation::Horizontal, 6);
    buttons.set_halign(gtk::Align::End);
    buttons.append(&cancel);
    buttons.append(&sign_in);
    let content = gtk::Box::builder()
        .orientation(gtk::Orientation::Vertical)
        .spacing(12)
        .margin_top(18)
        .margin_bottom(18)
        .margin_start(18)
        .margin_end(18)
        .build();
    content.append(&text);
    content.append(&user);
    content.append(&password);
    content.append(&buttons);
    dialog.set_child(Some(&content));

    let (s, u, p, d) = (
        Rc::clone(shared),
        user.clone(),
        password.clone(),
        dialog.clone(),
    );
    sign_in.connect_clicked(move |_| {
        answer(&s, key, Some((u.text().to_string(), p.text().to_string())));
        d.close();
    });
    let d = dialog.clone();
    cancel.connect_clicked(move |_| d.close());
    let s = Rc::clone(shared);
    dialog.connect_close_request(move |_| {
        answer(&s, key, None);
        glib::Propagation::Proceed
    });
    let p = password.clone();
    user.connect_activate(move |_| {
        p.grab_focus();
    });
    let b = sign_in.clone();
    password.connect_activate(move |_| b.emit_clicked());

    if let Some(asking) = shared.auths.borrow_mut().get_mut(&key) {
        asking.dialog = Some(dialog.clone());
    }
    dialog.present();
    user.grab_focus();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn superseded_loads_and_downloads_are_not_failures_a_gio_cancel_is() {
        let cancelled = glib::Error::new(NetworkError::Cancelled, "x");
        let io_cancelled = glib::Error::new(gio::IOErrorEnum::Cancelled, "x");
        let download = glib::Error::new(PolicyError::FrameLoadInterruptedByPolicyChange, "x");
        assert_eq!(problem_of(&cancelled), None);
        assert_eq!(problem_of(&download), None);
        // No one's Stop: the program tries it once more.
        assert_eq!(problem_of(&io_cancelled), Some(LoadProblem::Interrupted));
    }

    #[test]
    fn failures_by_kind() {
        let of = |e: glib::Error| problem_of(&e);
        assert_eq!(
            of(glib::Error::new(NetworkError::Transport, "x")),
            Some(LoadProblem::Unreachable)
        );
        assert_eq!(
            of(glib::Error::new(gio::IOErrorEnum::ConnectionRefused, "x")),
            Some(LoadProblem::Unreachable)
        );
        assert_eq!(
            of(glib::Error::new(NetworkError::FileDoesNotExist, "x")),
            Some(LoadProblem::NotFound)
        );
        assert_eq!(
            of(glib::Error::new(PolicyError::CannotShowUri, "x")),
            Some(LoadProblem::Unsupported)
        );
        assert_eq!(
            of(glib::Error::new(PolicyError::CannotUseRestrictedPort, "x")),
            Some(LoadProblem::Blocked)
        );
    }

    #[test]
    fn certificate_flags_become_problems_in_order() {
        use gio::TlsCertificateFlags as F;
        assert_eq!(
            problems_of(F::EXPIRED | F::UNKNOWN_CA),
            vec![TlsProblem::UnknownIssuer, TlsProblem::Expired]
        );
        assert!(problems_of(F::empty()).is_empty());
        assert_eq!(problems_of(F::GENERIC_ERROR), vec![TlsProblem::Other]);
    }
}
