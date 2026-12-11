//! What the core answers when an emitted event's command is not done, as
//! the bytes the shell's typed layer reads: a refusal the user can answer,
//! as the phrase the shell shows (a `PhraseMessage`), or the error itself
//! (an `ErrorMessage`).

use amboss_shell_ffi::EmitRefusal;
use app_wiring::api::runtime_api::ProcessingError;

/// An emitted event the core did not do, as the transport hands it on.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Refusal(pub EmitRefusal);

impl From<ProcessingError> for Refusal {
    fn from(error: ProcessingError) -> Self {
        Self(match app_wiring::i18n::refusal(&error) {
            Some(phrase) => EmitRefusal::Refused(app_wiring::i18n::to_flat(&phrase)),
            None => EmitRefusal::Failed(error.to_flat()),
        })
    }
}
