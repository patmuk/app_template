//! The command the app's start fires: the app model's `#[internal]`
//! `app_started`, which names the other models' start commands as
//! follow-ups.

use app_core::api::runtime_api::Events;
use app_core::api::shell_api::cqrs::AppModelCommand;

pub(crate) fn start_command() -> Events {
    AppModelCommand::AppStarted.into()
}
