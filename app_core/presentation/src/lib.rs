//! What every shell takes from the core to present the app: the app's
//! constants, handed with the open's answer before a shell shows anything
//! ([`constants`]), and the pure functions a shell calls synchronously, on
//! its own thread, while the user acts (`#[amboss::shell_fn]`). No model:
//! a function here is one of its arguments alone; `app_core` owns the
//! models that hold these values.

// A panic in a shell function ends the shell's call "not made": every
// failure is a value. Tests may unwrap freely.
#![cfg_attr(
    not(test),
    deny(
        clippy::unwrap_used,
        clippy::expect_used,
        clippy::panic,
        clippy::indexing_slicing
    )
)]

pub mod constants;
pub mod start_failed;
pub mod todo_title;
