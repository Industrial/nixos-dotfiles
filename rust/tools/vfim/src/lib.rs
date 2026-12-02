//! vfim: file integrity monitoring for the paths outside the Nix store. A
//! signed baseline of `/etc`, `/boot` and any chosen paths, rechecked on an
//! id_effect Schedule, reported as JSON and as node_exporter textfile metrics
//! (and from there through Prometheus and Alertmanager to ntfy).
//!
//! The source is Voltaic (`src/*.vlt`); `build.rs` compiles it into `OUT_DIR`
//! and these `include!`s are the only Rust in the library. NAR hashing, the
//! sha256 forms and ed25519 signing are nix-store-core's (`../nix-store-core`);
//! what is vfim's own is the walk (`scan`), the signed baseline (`baseline`),
//! the comparison (`check`), the reports (`report`), the command line (`cli`)
//! and the program (`app`).

// Lints on the *shape* of Voltaic's emitted Rust, not on decisions in the
// source (the same set as rust/tools/vverify).
#![allow(
    clippy::no_effect,
    clippy::unused_unit,
    clippy::collapsible_if,
    clippy::manual_flatten,
    clippy::just_underscores_and_digits,
    clippy::redundant_closure,
    clippy::needless_borrows_for_generic_args,
    clippy::field_reassign_with_default
)]

pub mod scan {
    include!(concat!(env!("OUT_DIR"), "/scan.rs"));
}

pub mod baseline {
    include!(concat!(env!("OUT_DIR"), "/baseline.rs"));
}

pub mod check {
    include!(concat!(env!("OUT_DIR"), "/check.rs"));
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
