//! vwatch: watches the upstream security baselines this repository depends on
//! (#348) and reports each change once. Deterministic, no LLM in the loop, and
//! nothing is ever applied: a change becomes a finding (a Markdown file in the
//! state directory and, when issues are on, one GitHub issue updated in place).
//!
//! The source is Voltaic (`src/*.vlt`); `build.rs` compiles it into `OUT_DIR`
//! and these `include!`s are the only Rust in the library:
//!
//!   finding   a finding, its marker line and its issue body
//!   stig      the Anduril NixOS STIG: XCCDF facts, the control diff, the finding
//!   openssh   OpenSSH portable releases against the pinned version
//!   github    tracked upstreams: releases, tags and commit activity
//!   config    the JSON configuration the NixOS module writes
//!   caps      the network and the issue tracker, live and scripted
//!   watch     one run: every source, its findings, the state and the metrics
//!   app       the command line and the daemon

// Lints on the *shape* of Voltaic's emitted Rust, not on decisions in the
// source (the same set as rust/tools/vexporter).
#![allow(
    clippy::match_like_matches_macro,
    clippy::assign_op_pattern,
    clippy::no_effect,
    clippy::unused_unit,
    clippy::collapsible_if,
    clippy::collapsible_else_if,
    clippy::manual_flatten,
    clippy::just_underscores_and_digits,
    clippy::redundant_closure,
    clippy::needless_borrow,
    clippy::needless_borrows_for_generic_args,
    clippy::field_reassign_with_default
)]

macro_rules! voltaic {
    ($name:ident) => {
        pub mod $name {
            include!(concat!(env!("OUT_DIR"), "/", stringify!($name), ".rs"));
        }
    };
}

voltaic!(finding);
voltaic!(stig);
voltaic!(openssh);
voltaic!(github);
voltaic!(config);
voltaic!(caps);
voltaic!(watch);
voltaic!(app);
