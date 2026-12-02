//! vsecrets: secret lifecycle on top of sops-nix (#368). sops-nix stays the
//! delivery mechanism (ADR-0015); vsecrets says what it does not: which
//! secrets are due for rotation or expired, which keys have no declared
//! lifecycle, and who can read each decrypted secret on a host, checked
//! against what was declared. It never decrypts anything.
//!
//! The source is Voltaic (`src/*.vlt`); `build.rs` compiles it into `OUT_DIR`
//! and these `include!`s are the only Rust in the library: the manifest and
//! sops metadata (`manifest`), dates (`times`), who can read (`readers`), the
//! audit (`lifecycle`), the reports (`report`), the command line (`cli`) and
//! the program (`app`).

// Lints on the *shape* of Voltaic's emitted Rust, not on decisions in the
// source (the same set as rust/tools/vfim).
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

pub mod manifest {
    include!(concat!(env!("OUT_DIR"), "/manifest.rs"));
}

pub mod times {
    include!(concat!(env!("OUT_DIR"), "/times.rs"));
}

pub mod readers {
    include!(concat!(env!("OUT_DIR"), "/readers.rs"));
}

pub mod lifecycle {
    include!(concat!(env!("OUT_DIR"), "/lifecycle.rs"));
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
