//! vleak: credential scanning of the world-readable Nix store (#367).
//!
//! The store is readable by every local user by design, so anything that
//! lands in it (a `path:` copy of a working tree with `.git` and a login in
//! it, #266; a secret interpolated into a unit file) is exposed. vleak reads
//! store paths as an unprivileged user and matches them against gitleaks'
//! rules (as data) and its own store-specific overlay, and reports the path,
//! the rule and a hash prefix of each finding, never the secret.
//!
//! The source is Voltaic (`src/*.vlt`); `build.rs` compiles it into `OUT_DIR`
//! and these `include!`s are the only Rust in the library.

// Lints on the *shape* of Voltaic's emitted Rust, not on decisions in the
// source (the same set as rust/tools/vverify).
#![allow(
    clippy::no_effect,
    clippy::unused_unit,
    clippy::collapsible_if,
    clippy::collapsible_else_if,
    clippy::manual_flatten,
    clippy::just_underscores_and_digits,
    clippy::redundant_closure,
    clippy::needless_borrows_for_generic_args,
    clippy::field_reassign_with_default,
    clippy::match_like_matches_macro
)]

pub mod rules {
    include!(concat!(env!("OUT_DIR"), "/rules.rs"));
}

pub mod scan {
    include!(concat!(env!("OUT_DIR"), "/scan.rs"));
}

pub mod allow {
    include!(concat!(env!("OUT_DIR"), "/allow.rs"));
}

pub mod state {
    include!(concat!(env!("OUT_DIR"), "/state.rs"));
}

pub mod report {
    include!(concat!(env!("OUT_DIR"), "/report.rs"));
}

pub mod cli {
    include!(concat!(env!("OUT_DIR"), "/cli.rs"));
}

pub mod app {
    include!(concat!(env!("OUT_DIR"), "/app.rs"));
}
