//! A start that failed, as every shell's start-failed screen tells it:
//! what to do and what it offers – the core's start-failed rule, asked
//! through its shell function as every shell asks it ([`StartFailed::help`])
//! –, and the core's text of the error, which the screen shows and copies
//! for a report. Read from the failed open's answer (an `OpenAnswer`), as
//! every shell reads it: why and whether opening again may work are the
//! answer's, never a shell's guess.

use app_wiring::api::runtime_api::{ProcessingError, call_shell_fn};
use app_wiring::runtime::{OpenFailed, failed_open_answer};

use crate::layer::shell_fns::{CallError, ShellFns};
use crate::layer::{
    AppConstants, OpenAnswer, OpenFailure, OpenOutcome, StartHelp, StartInstruction, TextPhrase,
};
use crate::{CoreError, shell_call};

/// Why the app did not start.
#[derive(Debug, Clone, PartialEq)]
pub struct StartFailed {
    /// Why, as Amboss read it off what failed; `None` for an open that was
    /// not made at all (a bug: the core was not reached).
    pub reason: Option<OpenFailure>,
    /// Whether opening again may work, as the answer says it.
    pub may_open_again: bool,
    /// The core's text of the error (or why the open was not made): what
    /// the screen shows and copies.
    pub message: String,
    /// The app's constants the failed open answered with; none for an open
    /// not made.
    pub constants: Option<AppConstants>,
}

impl StartFailed {
    /// The failure a failed open's answer (`OpenAnswer`'s bytes) tells.
    ///
    /// # Errors
    /// `Unreadable` for bytes this build cannot read or an answer of an open
    /// that did not fail.
    pub fn from_answer(bytes: &[u8]) -> Result<Self, CoreError> {
        let OpenAnswer { constants, outcome } =
            OpenAnswer::from_bytes(bytes).map_err(CoreError::Unreadable)?;
        match outcome {
            OpenOutcome::Failed {
                reason,
                may_open_again,
                message,
                ..
            } => Ok(Self {
                reason: Some(reason),
                may_open_again,
                message,
                constants: Some(constants),
            }),
            OpenOutcome::Opened { .. } => Err(CoreError::Unreadable(
                app_wiring::flat::FlatError::missing("a failed open's outcome"),
            )),
        }
    }

    /// The failure of an open the shell made itself – a Rust shell's load
    /// of the state (`LoadedRuntime::new`) –, read as every shell reads it:
    /// through the failed open's answer.
    ///
    /// # Errors
    /// `Unreadable` for an answer this build cannot read.
    pub fn of_open(failed: OpenFailed<ProcessingError>) -> Result<Self, CoreError> {
        Self::from_answer(&failed_open_answer(failed))
    }

    /// An open that was not made at all – the platform's failure before the
    /// core was reached –, with why: a bug, to report.
    pub fn not_made(reason: impl Into<String>) -> Self {
        Self {
            reason: None,
            may_open_again: false,
            message: reason.into(),
            constants: None,
        }
    }

    /// What the screen tells and offers: the core's start-failed rule
    /// (`presentation::start_failed`), asked through its shell function on
    /// the caller's thread – no runtime is needed.
    ///
    /// # Errors
    /// The call's failure: the shell then tells the error line alone.
    pub fn help(&self) -> Result<StartHelp, CoreError> {
        ShellFns(|kind, args: &[u8]| shell_call(call_shell_fn(kind, args)))
            .start_help(self.reason, self.may_open_again)
            .map_err(|error| match error {
                CallError::Call(error) => error,
                CallError::Read(unreadable) => CoreError::Unreadable(unreadable),
            })
    }

    /// The line under it: the core's text of the error, in the catalog's
    /// `start-failed`.
    pub fn error_line(&self) -> TextPhrase {
        TextPhrase::StartFailed {
            reason: self.message.clone(),
        }
    }
}

/// The phrase the screen words `instruction` with: the catalog's
/// `start-failed-<instruction>`.
pub fn instruction_phrase(instruction: StartInstruction) -> TextPhrase {
    match instruction {
        StartInstruction::StorageFull => TextPhrase::StartFailedStorageFull,
        StartInstruction::NoAccess => TextPhrase::StartFailedNoAccess,
        StartInstruction::Unreadable => TextPhrase::StartFailedUnreadable,
        StartInstruction::NewerVersion => TextPhrase::StartFailedNewerVersion,
        StartInstruction::Bug => TextPhrase::StartFailedBug,
        StartInstruction::Other => TextPhrase::StartFailedOther,
    }
}

#[cfg(test)]
mod tests {
    use super::{StartFailed, instruction_phrase};
    use crate::layer::{OpenFailure, StartAction, StartHelp, StartInstruction, TextPhrase};

    fn failed(reason: OpenFailure, may_open_again: bool) -> StartFailed {
        StartFailed {
            reason: Some(reason),
            may_open_again,
            message: "the core's text".to_string(),
            constants: None,
        }
    }

    // Scenario: a failed open is told as the core's start-failed rule says
    // it, asked through its shell function as every shell asks it – a
    // state that does not load offers to start fresh, one out of reach to
    // try again, an open not made is a bug with nothing to try –, the
    // core's text on the line under it.
    #[test]
    fn the_screen_tells_what_the_cores_rule_says() {
        let cases = [
            (
                failed(OpenFailure::Unreadable, false),
                StartInstruction::Unreadable,
                vec![StartAction::StartFresh],
            ),
            (
                failed(OpenFailure::NoAccess, true),
                StartInstruction::NoAccess,
                vec![StartAction::TryAgain],
            ),
            (
                StartFailed::not_made("no library"),
                StartInstruction::Bug,
                vec![],
            ),
        ];
        for (failure, instruction, actions) in cases {
            assert_eq!(
                failure.help().expect("the rule answers"),
                StartHelp {
                    instruction,
                    actions
                },
                "{failure:?}"
            );
            assert_eq!(
                failure.error_line(),
                TextPhrase::StartFailed {
                    reason: failure.message.clone()
                }
            );
        }
    }

    // Scenario: each instruction is worded by a phrase of its own – no two
    // tell the user the same.
    #[test]
    fn each_instruction_has_a_phrase_of_its_own() {
        let phrases = [
            StartInstruction::StorageFull,
            StartInstruction::NoAccess,
            StartInstruction::Unreadable,
            StartInstruction::NewerVersion,
            StartInstruction::Bug,
            StartInstruction::Other,
        ]
        .map(instruction_phrase);
        for (at, phrase) in phrases.iter().enumerate() {
            assert!(!phrases[..at].contains(phrase), "{phrase:?} twice");
        }
    }
}
