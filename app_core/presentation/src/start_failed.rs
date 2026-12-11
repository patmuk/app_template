//! The start-failed rule: what every shell's start-failed screen tells the
//! user to do and what it offers, from why the open failed and whether
//! opening again may work – the failed open's answer's `reason` and
//! `may_open_again`. A shell function: it needs no runtime, so a shell asks
//! it after an open that failed. Every shell words the instruction from the
//! catalog (`start-failed-<instruction>`).

use amboss_core::OpenFailure;

/// What the start-failed screen tells the user to do: a phrase of the
/// catalog each, named as the phrase (`StorageFull` is
/// `start-failed-storage-full`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StartInstruction {
    /// Free some space, then try again.
    StorageFull,
    /// Unlock or restart the device, check the app's permissions, then try
    /// again.
    NoAccess,
    /// The data does not load: start fresh, the old data kept aside.
    Unreadable,
    /// Data of a newer version of the app: update it.
    NewerVersion,
    /// A mistake in the app: report it with the error's text.
    Bug,
    /// Something Amboss names no cause for kept the app from opening.
    Other,
}

/// What the start-failed screen offers besides copying the error's text.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StartAction {
    /// Open again.
    TryAgain,
    /// Set the state aside – once the user confirmed that it is kept, not
    /// lost – and open again on an empty one.
    StartFresh,
}

/// What the start-failed screen tells and offers.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StartHelp {
    pub instruction: StartInstruction,
    /// In the order the screen shows them.
    pub actions: Vec<StartAction>,
}

/// What the start-failed screen tells and offers for an open that failed
/// for `reason` – none for an open that was not made at all, a bug: the
/// core was not reached –, opening again possibly working as
/// `may_open_again` says (the answer's, never a shell's guess): "Try again"
/// where it may work, "Start fresh" only for a state that does not load.
#[amboss::shell_fn]
pub fn start_help(reason: Option<OpenFailure>, may_open_again: bool) -> StartHelp {
    let instruction = match reason {
        Some(OpenFailure::StorageFull) => StartInstruction::StorageFull,
        Some(OpenFailure::NoAccess) => StartInstruction::NoAccess,
        Some(OpenFailure::Unreadable) => StartInstruction::Unreadable,
        Some(OpenFailure::NewerVersion) => StartInstruction::NewerVersion,
        Some(OpenFailure::ShellMistake | OpenFailure::Panicked) | None => StartInstruction::Bug,
        Some(OpenFailure::Other) => StartInstruction::Other,
    };
    let try_again = may_open_again.then_some(StartAction::TryAgain);
    let start_fresh = (reason == Some(OpenFailure::Unreadable)).then_some(StartAction::StartFresh);
    StartHelp {
        instruction,
        actions: try_again.into_iter().chain(start_fresh).collect(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    // Scenario: the open fails for each reason Amboss names, each with
    // whether opening again may work as the answer says it: the screen
    // tells what to do – free space, reach the data, start fresh, update,
    // report – and offers "Try again" only where it may work, "Start
    // fresh" only for a state that does not load; an open not made is a
    // bug to report, with nothing to try.
    #[test]
    fn each_reason_tells_what_to_do_and_offers_its_actions() {
        use StartAction::{StartFresh, TryAgain};
        let cases = [
            (
                Some(OpenFailure::StorageFull),
                true,
                StartInstruction::StorageFull,
                vec![TryAgain],
            ),
            (
                Some(OpenFailure::NoAccess),
                true,
                StartInstruction::NoAccess,
                vec![TryAgain],
            ),
            (
                Some(OpenFailure::Unreadable),
                false,
                StartInstruction::Unreadable,
                vec![StartFresh],
            ),
            (
                Some(OpenFailure::NewerVersion),
                false,
                StartInstruction::NewerVersion,
                vec![],
            ),
            (
                Some(OpenFailure::ShellMistake),
                false,
                StartInstruction::Bug,
                vec![],
            ),
            (
                Some(OpenFailure::Panicked),
                false,
                StartInstruction::Bug,
                vec![],
            ),
            (
                Some(OpenFailure::Other),
                true,
                StartInstruction::Other,
                vec![TryAgain],
            ),
            (
                Some(OpenFailure::Other),
                false,
                StartInstruction::Other,
                vec![],
            ),
            (None, false, StartInstruction::Bug, vec![]),
        ];
        for (reason, may_open_again, instruction, actions) in cases {
            assert_eq!(
                start_help(reason, may_open_again),
                StartHelp {
                    instruction,
                    actions
                },
                "{reason:?}, {may_open_again}"
            );
        }
    }
}
