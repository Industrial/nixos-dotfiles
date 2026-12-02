//! vaudit: audit log summaries for STIG evidence. auditd's own log
//! (`/var/log/audit/audit.log*`) is read from where the last pass stopped,
//! summarised per rule key (`-k`) and per UTC day, and published as
//! node_exporter textfile metrics, a counts-only `vaudit.json` for vposture,
//! and one JSON and one Markdown evidence report per day in a bounded store.
//! The journal is read for what only it carries: the kernel's lost, backlog
//! and rate-limit messages and auditd's disk space notices.
//!
//! The source is Voltaic (`src/*.vlt`); `build.rs` compiles it into `OUT_DIR`
//! and these `include!`s are the only Rust in the library: the record parser
//! (`record`), the day's counts (`day`), the log and journal readers
//! (`source`), the state and the evidence store (`store`), the renderings
//! (`render`), the command line (`cli`) and the program (`app`).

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

pub mod record {
    include!(concat!(env!("OUT_DIR"), "/record.rs"));
}

pub mod day {
    include!(concat!(env!("OUT_DIR"), "/day.rs"));
}

pub mod source {
    include!(concat!(env!("OUT_DIR"), "/source.rs"));
}

pub mod render {
    include!(concat!(env!("OUT_DIR"), "/render.rs"));
}

pub mod store {
    include!(concat!(env!("OUT_DIR"), "/store.rs"));
}

pub mod cli {
    include!(concat!(env!("OUT_DIR"), "/cli.rs"));
}

pub mod app {
    include!(concat!(env!("OUT_DIR"), "/app.rs"));
}
