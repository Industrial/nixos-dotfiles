//! Scriptlets and procedural filters (src/cosmetic.vlt) on a site's first
//! load. Injected content applies from a view's next load, and a page's
//! load is under way by the time `LoadStarted` reaches the program, so the
//! first navigation to a host this session is held here (decide-policy)
//! while the program answers: `CosmeticWanted` out, the host's group
//! (`SetUserContent`) and `CosmeticDone` back, then the navigation goes
//! ahead with the content on the view. Each host is asked once; a held
//! navigation goes ahead anyway after `HOLD`, so a program that cannot
//! answer delays a page, never stops it.

use std::collections::{HashMap, HashSet};
use std::rc::Rc;
use std::time::Duration;

use gtk4::glib;
use webkit6::prelude::*;
use webkit6::{NavigationPolicyDecision, PolicyDecision, PolicyDecisionType};

use super::Shared;
use crate::ui::UiEvent;

/// The longest a navigation waits for the program.
const HOLD: Duration = Duration::from_millis(1500);

/// The hosts answered this session, and the navigations waiting per host.
pub(super) struct Held<D> {
    known: HashSet<String>,
    waiting: HashMap<String, Vec<D>>,
}

impl<D> Default for Held<D> {
    fn default() -> Self {
        Self {
            known: HashSet::new(),
            waiting: HashMap::new(),
        }
    }
}

/// What a navigation to a host does.
#[derive(Debug, PartialEq, Eq)]
enum Step<D> {
    /// The host is answered: it goes now.
    Go(D),
    /// It waits behind the ask already out for the host.
    Wait,
    /// It waits, and the host is to be asked.
    Ask,
}

impl<D> Held<D> {
    fn hold(&mut self, host: &str, decision: D) -> Step<D> {
        if self.known.contains(host) {
            return Step::Go(decision);
        }
        let first = !self.waiting.contains_key(host);
        self.waiting
            .entry(host.to_string())
            .or_default()
            .push(decision);
        if first { Step::Ask } else { Step::Wait }
    }

    /// The program answered for `host`: it is known, its navigations go.
    fn done(&mut self, host: &str) -> Vec<D> {
        self.known.insert(host.to_string());
        self.waiting.remove(host).unwrap_or_default()
    }

    /// No answer in time: the navigations go; the host is asked again next.
    fn expired(&mut self, host: &str) -> Vec<D> {
        self.waiting.remove(host).unwrap_or_default()
    }
}

/// The host whose cosmetic content a navigation needs: a main-frame
/// navigation to an http(s) page.
fn host_of(decision: &PolicyDecision, kind: PolicyDecisionType) -> Option<String> {
    if kind != PolicyDecisionType::NavigationAction {
        return None;
    }
    let action = decision
        .downcast_ref::<NavigationPolicyDecision>()?
        .navigation_action()?;
    if action.frame_name().is_some() {
        return None;
    }
    let uri = action.request()?.uri()?;
    crate::blocker::host_of(&uri)
}

/// decide-policy: true when the navigation is held (decided later).
pub(super) fn decide(
    shared: &Rc<Shared>,
    decision: &PolicyDecision,
    kind: PolicyDecisionType,
) -> bool {
    let Some(host) = host_of(decision, kind) else {
        return false;
    };
    let step = shared.cosmetic.borrow_mut().hold(&host, decision.clone());
    match step {
        Step::Go(_) => false,
        Step::Wait => true,
        Step::Ask => {
            shared.outbox.emit(UiEvent::CosmeticWanted(host.clone()));
            let s = shared.clone();
            glib::timeout_add_local_once(HOLD, move || {
                let late = s.cosmetic.borrow_mut().expired(&host);
                if !late.is_empty() {
                    eprintln!(
                        "vwebbrowser: no cosmetic filters for {host} in time; loading without"
                    );
                }
                late.iter().for_each(PolicyDecision::use_);
            });
            true
        }
    }
}

/// The program's `CosmeticDone`: the host's held navigations go ahead (its
/// group was sent just before, so they load with it).
pub(super) fn done(shared: &Shared, host: &str) {
    let ready = shared.cosmetic.borrow_mut().done(host);
    ready.iter().for_each(PolicyDecision::use_);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_host_is_asked_once_and_its_navigations_go_when_answered() {
        let mut held = Held::default();
        assert_eq!(held.hold("site.test", 1), Step::Ask);
        assert_eq!(held.hold("site.test", 2), Step::Wait);
        assert_eq!(held.hold("other.test", 3), Step::Ask);
        assert_eq!(held.done("site.test"), vec![1, 2]);
        assert_eq!(held.hold("site.test", 4), Step::Go(4));
        assert_eq!(held.done("site.test"), Vec::<i32>::new());
    }

    #[test]
    fn an_unanswered_host_goes_after_the_hold_and_is_asked_again() {
        let mut held = Held::default();
        assert_eq!(held.hold("site.test", 1), Step::Ask);
        assert_eq!(held.expired("site.test"), vec![1]);
        assert_eq!(held.expired("site.test"), Vec::<i32>::new());
        assert_eq!(held.hold("site.test", 2), Step::Ask);
    }
}
