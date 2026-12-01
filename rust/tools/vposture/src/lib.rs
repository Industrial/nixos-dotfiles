//! vposture: a per-host security scorecard (GH-347) and exposure inventory
//! (GH-351). The declared half scores the facts `lib/posture.nix` reads from a
//! host's evaluated configuration (CI gates it against a pinned baseline); the
//! observed half reads the running host as its own unprivileged user and
//! writes node_exporter's textfile `vposture.prom` and `vposture.json`.
//!
//! The source is Voltaic (`src/*.vlt`); `build.rs` compiles it into `OUT_DIR`
//! and these `include!`s are the only Rust in the library: `check` (the
//! scorecard and its renderings), `exposure` (sockets and the allowlist),
//! `declared` and `observed` (the two halves), `gate` (the never-regress
//! comparison) and `app` (the CLI and the daemon).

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

voltaic!(check);
voltaic!(exposure);
voltaic!(declared);
voltaic!(observed);
voltaic!(gate);
voltaic!(app);
