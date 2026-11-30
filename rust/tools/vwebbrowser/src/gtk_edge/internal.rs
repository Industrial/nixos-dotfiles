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
    URISchemeResponse, WebContext, WebView,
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

/// HTTPS-only: the https address to load in place of `uri`, unless the
/// mode is off, `uri` is not a plain http page of a non-local site
/// (`privacy::upgrade_of`), or its host was allowed over http.
pub(super) fn upgraded(shared: &Shared, uri: &str) -> Option<String> {
    let on = shared
        .config
        .borrow()
        .as_ref()
        .is_some_and(|c| c.https_only);
    if !on {
        return None;
    }
    let https = crate::privacy::upgrade_of(uri)?;
    let host = crate::privacy::host_of(uri);
    (!shared.http_allowed.borrow().contains(&host)).then_some(https)
}

/// `decide-policy` for one view: the gate for navigations; true when the
/// edge decided (the navigation is ignored), false to let WebKit decide.
pub(super) fn decide(
    view: &WebView,
    tag: &Tag,
    shared: &Rc<Shared>,
    decision: &PolicyDecision,
    kind: PolicyDecisionType,
) -> bool {
    match kind {
        PolicyDecisionType::NavigationAction => {
            navigation(tag, shared, decision) || upgrade(view, tag, shared, decision)
        }
        PolicyDecisionType::NewWindowAction => navigation(tag, shared, decision),
        PolicyDecisionType::Response => super::downloads::response(shared, decision),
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

/// HTTPS-only for a navigation the gate let pass: a plain http target is
/// ignored and its https address loaded in its place (HttpsUpgraded).
/// WebKitGTK asks this for frames too and cannot tell them apart, so
/// `Other` navigations (a frame's own load is one) are left to the
/// main-frame check in `view::wire` (load-changed); a link or form in a
/// frame is treated as the page's (README, known gaps).
fn upgrade(view: &WebView, tag: &Tag, shared: &Shared, decision: &PolicyDecision) -> bool {
    let Some(action) = decision
        .downcast_ref::<NavigationPolicyDecision>()
        .and_then(|d| d.navigation_action())
    else {
        return false;
    };
    if action.navigation_type() == NavigationType::Other && !action.is_redirect() {
        return false;
    }
    let target = action
        .request()
        .and_then(|r| r.uri())
        .map(|u| u.to_string())
        .unwrap_or_default();
    let Some(https) = upgraded(shared, &target) else {
        return false;
    };
    decision.ignore();
    tag.emit(shared, move |tab| UiEvent::HttpsUpgraded {
        tab,
        from: target,
    });
    super::view::load_as_is(shared, view, &https);
    true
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
