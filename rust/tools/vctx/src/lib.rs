//! vctx (GH-355): policy-enforcing read, search, tree and glob for agents,
//! served over MCP on stdio. It replaces lean-ctx's `ctx_read`, `ctx_search`,
//! `ctx_tree` and `ctx_glob` on the default agent path.
//!
//! Every path a tool touches goes through one policy (`policy`): built-in deny
//! globs for credentials (plus any a policy file adds, never fewer) and allowed
//! roots. A refused path is never opened, and every call writes one audit line
//! (`audit`): the tool, the decision and the paths, never contents. vctx runs no
//! commands and opens no sockets: it has no tool that could.
//!
//! The source is Voltaic (`src/*.vlt`); `build.rs` compiles it into `OUT_DIR`
//! and these `include!`s are the only Rust in the library.

// Lints on the *shape* of Voltaic's emitted Rust, not on decisions in the
// source (the same set as rust/tools/vlocate).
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
    clippy::field_reassign_with_default,
    clippy::single_match,
    clippy::unnecessary_to_owned,
    // Voltaic has no octal literals: the audit log's mode is written 384 (0o600).
    clippy::non_octal_unix_permissions
)]

macro_rules! voltaic {
    ($name:ident) => {
        pub mod $name {
            include!(concat!(env!("OUT_DIR"), "/", stringify!($name), ".rs"));
        }
    };
}

voltaic!(policy);
voltaic!(audit);
voltaic!(view);
voltaic!(walk);
voltaic!(lang);
voltaic!(index);
voltaic!(tools);
voltaic!(shell);
voltaic!(posix);
voltaic!(hook);
voltaic!(rewrite);
voltaic!(dedup);
voltaic!(cli);
voltaic!(render);
voltaic!(mcp);
voltaic!(app);
