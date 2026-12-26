//! vtailnet: the tailnet policy's tool (#352, #657), replacing tailscale/apply.sh and
//! tailscale/lockout-check.sh. `fetch`, `diff`, `validate` and `rollback` talk to the
//! Tailscale API; `check` probes the fleet from every online host; `apply --yes` is the
//! guarded apply: save the live policy, validate, check before, post with If-Match,
//! check after, and post the saved policy back if the after-check fails.
//!
//! The source is Voltaic (`src/*.vlt`); `build.rs` compiles it into `OUT_DIR` and these
//! `include!`s are the only Rust in the library: `common` (the error), `policy` (the
//! pure parsing: HuJSON hosts, facts, tailscale status, API answers), `probe` (the pure
//! probe plan, script and verdict), `api` (the Tailscale API capability, live and in
//! memory), `fleet` (running probe scripts, live and scripted), `check` (the lockout
//! check), `apply` (the guarded apply and the rollback), `cli` and `app`.

// Lints on the *shape* of Voltaic's emitted Rust, not on decisions in the
// source (the same set as Industrial/id_vagent).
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
    clippy::explicit_counter_loop
)]

macro_rules! voltaic {
    ($name:ident) => {
        pub mod $name {
            include!(concat!(env!("OUT_DIR"), "/", stringify!($name), ".rs"));
        }
    };
}

voltaic!(common);
voltaic!(policy);
voltaic!(probe);
voltaic!(api);
voltaic!(fleet);
voltaic!(check);
voltaic!(apply);
voltaic!(cli);
voltaic!(app);
