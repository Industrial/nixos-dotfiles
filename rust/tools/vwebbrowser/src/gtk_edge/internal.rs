//! Internal pages on the GTK side: the `vwb` scheme and the gate
//! (`src/pages.vlt` has the rules and the HTML).
//!
//! - [`register`]: `vwb` on WebKit's default context, which every view uses,
//!   as a local, display-isolated, no-access, secure scheme: a web origin can
//!   neither show a `vwb:` page (link, frame, image) nor read one.
//! - [`decide`]: every navigation (`decide-policy`) passes `pages::gate`
//!   through the view's [`Gatekeeper`](super::view::Gatekeeper). A refused
//!   one is ignored and reported (`InternalRefused`); a `vwb-action:` link
//!   on an internal page is ignored and handed to the program
//!   (`InternalAction`).
//! - [`requested`]: a scheme request is served only for the navigation the
//!   gate admitted (so never a subresource); the program renders it and
//!   [`respond`] sends it with `pages::CSP`.

use std::rc::Rc;

use gtk::{gio, glib};
use gtk4 as gtk;
use webkit6::prelude::*;
use webkit6::{
    NavigationPolicyDecision, NavigationType, PolicyDecision, PolicyDecisionType, URISchemeRequest,
    URISchemeResponse, WebContext,
};

use super::Shared;
use super::view::Tag;
use crate::pages::{self, Gate};
use crate::ui::UiEvent;

/// `vwb` on the default web context, once (on activate, before any view).
pub(super) fn register(shared: &Rc<Shared>) {
    let Some(context) = WebContext::default() else {
        eprintln!("vwebbrowser: no web context; internal pages are unavailable");
        return;
    };
    if let Some(security) = context.security_manager() {
        security.register_uri_scheme_as_local(pages::SCHEME);
        security.register_uri_scheme_as_display_isolated(pages::SCHEME);
        security.register_uri_scheme_as_no_access(pages::SCHEME);
        security.register_uri_scheme_as_secure(pages::SCHEME);
    }
    let s = Rc::clone(shared);
    context.register_uri_scheme(pages::SCHEME, move |request| requested(&s, request));
}

/// `decide-policy` for one view: the gate for navigations; true when the
/// edge decided (the navigation is ignored), false to let WebKit decide.
pub(super) fn decide(
    tag: &Tag,
    shared: &Rc<Shared>,
    decision: &PolicyDecision,
    kind: PolicyDecisionType,
) -> bool {
    match kind {
        PolicyDecisionType::NavigationAction | PolicyDecisionType::NewWindowAction => {
            navigation(tag, shared, decision)
        }
        PolicyDecisionType::Response => super::downloads::response(decision),
        _ => false,
    }
}

fn navigation(tag: &Tag, shared: &Shared, decision: &PolicyDecision) -> bool {
    let Some(action) = decision
        .downcast_ref::<NavigationPolicyDecision>()
        .and_then(|d| d.navigation_action())
    else {
        return false;
    };
    let target = action
        .request()
        .and_then(|r| r.uri())
        .map(|u| u.to_string())
        .unwrap_or_default();
    let back_forward = action.navigation_type() == NavigationType::BackForward;
    match tag.gate(|g| g.decide(&target, back_forward)) {
        Gate::Load | Gate::Pass => false,
        Gate::Act => {
            decision.ignore();
            tag.emit(shared, move |tab| UiEvent::InternalAction {
                tab,
                uri: target,
            });
            true
        }
        Gate::Refuse => {
            decision.ignore();
            tag.emit(shared, move |tab| UiEvent::InternalRefused {
                tab,
                uri: target,
            });
            true
        }
    }
}

/// A `vwb:` request: the admitted navigation goes to the program to render;
/// anything else fails at once.
fn requested(shared: &Shared, request: &URISchemeRequest) {
    let uri = request.uri().map(|u| u.to_string()).unwrap_or_default();
    let tag = request
        .web_view()
        .and_then(|view| shared.tags.borrow().get(&view).cloned());
    match tag {
        Some(tag) if tag.gate(|g| g.serve(&uri)) => {
            let id = shared.next_nonce();
            shared.requests.borrow_mut().insert(id, request.clone());
            tag.emit(shared, move |tab| UiEvent::InternalPageRequested {
                tab,
                request: id,
                uri,
            });
        }
        _ => {
            let mut e = glib::Error::new(
                gio::IOErrorEnum::PermissionDenied,
                "internal pages open only from the browser",
            );
            request.finish_error(&mut e);
        }
    }
}

/// The program's `InternalPageResponse`: the page, as UTF-8 HTML with the
/// internal pages' CSP.
pub(super) fn respond(shared: &Shared, request: u64, html: String) {
    let Some(pending) = shared.requests.borrow_mut().remove(&request) else {
        return;
    };
    let bytes = glib::Bytes::from_owned(html.into_bytes());
    let length = i64::try_from(bytes.len()).unwrap_or(i64::MAX);
    let stream = gio::MemoryInputStream::from_bytes(&bytes);
    let response = URISchemeResponse::new(&stream, length);
    response.set_content_type("text/html; charset=utf-8");
    let headers = webkit6::soup::MessageHeaders::new(webkit6::soup::MessageHeadersType::Response);
    headers.append("Content-Security-Policy", pages::CSP);
    headers.append("Cache-Control", "no-store");
    response.set_http_headers(headers);
    pending.finish_with_response(&response);
}
