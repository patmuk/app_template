//! The app's domain: its models, their commands and queries, the views the
//! shells show, and the one `#[generate_core_api]` call (`api`). Pure: no
//! IO, no async, no clock of its own – a command that needs now takes
//! `clock: &impl ClockEffects`.

// A panic inside a step poisons the models it holds (the runtime reloads
// them from the database, losing their unpersisted changes): production
// code handles every failure as a value. Tests may unwrap freely.
#![cfg_attr(
    not(test),
    deny(
        clippy::unwrap_used,
        clippy::expect_used,
        clippy::panic,
        clippy::indexing_slicing
    )
)]

pub mod api;
pub mod domain;
pub mod views;

#[cfg(test)]
mod test_clock;
