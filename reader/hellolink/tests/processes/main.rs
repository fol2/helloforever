//! The tests that wait on processes or a clock, in one test program so that cargo runs them
//! at the same time (each tests/*.rs is a program of its own, and the programs run one after
//! the other): the capture processes, `watch` with a world the test gives, and the parity of
//! `watch` with the Python one.
#![expect(
    clippy::unwrap_used,
    clippy::panic,
    clippy::cast_possible_truncation,
    clippy::fn_params_excessive_bools,
    reason = "a test program: a failed unwrap or a panic in a helper is the test's failure (clippy.toml's allow-*-in-tests reaches #[test] functions only), each cast makes a small test value, and a helper's bool picks a test case"
)]

#[path = "../common/mod.rs"]
mod common;

mod api;
mod assistant;
mod capture;
mod cli;
mod fake_capture;
mod fall_back;
mod follow;
mod pid_change;
mod slots;
mod stream_parity;
