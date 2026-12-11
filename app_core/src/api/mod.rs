//! The generated API: the commands and queries as enums, the app state
//! with a lock per model, the effects, the views, the SQL schema. Nothing
//! is written by hand here but the call.

use amboss::generate_core_api;

#[generate_core_api(
    // The crate is scanned: a model is a struct with
    // `#[derive(amboss::Model)]`, a view a function with `#[amboss::view]`.
    effects: ["amboss_capabilities::persistence", "amboss_capabilities::clock"],
    // The named order groups (`#[ordered(group)]`) and how many shell
    // commands each holds: a command marked into one by mistake, or left
    // out, fails the build, listing the group's commands.
    order_groups: [todos = 3],
)]
#[derive(Debug, Serialize, Deserialize)]
pub enum AppCoreApi {}
