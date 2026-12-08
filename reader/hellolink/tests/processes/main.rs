//! The tests that wait on processes or a clock, in one test program so that cargo runs them
//! at the same time (each tests/*.rs is a program of its own, and the programs run one after
//! the other): the capture processes, `watch` with a world the test gives, and the parity of
//! `watch` with the Python one.
#![allow(
    clippy::unwrap_used,
    clippy::expect_used,
    clippy::panic,
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss,
    clippy::cast_lossless,
    clippy::fn_params_excessive_bools,
    reason = "test program: a failed unwrap or a panic is the test's failure, a cast makes a test value, and a helper's bool picks a test case; clippy.toml's allow-*-in-tests reaches #[test] functions only, not their helpers"
)]

#[path = "../common/mod.rs"]
mod common;

mod api;
mod assistant;
mod capture;
mod cli;
mod fake_capture;
mod follow;
mod slots;
mod stream_parity;
