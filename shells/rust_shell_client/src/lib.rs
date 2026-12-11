//! The Rust shells' hold on the core – the CLI's and the integration
//! tests' –, as every shell's client holds it: the open answered with the
//! app's constants and the views named, an event emitted as the bytes the
//! schema's typed layer ([`layer`]) writes, a refusal read as its error
//! with the phrase to show, a view pulled with the digest of the bytes last
//! pulled, a query asked, a shell function called. No rule lives here, and
//! no state but the views last pulled. The shell picks the capabilities and
//! builds the runtime every bridge holds (`ShellRuntime`), without the
//! jobs' thread; the client emits through it as every shell does – numbered
//! at once, the command called on a thread of the runtime's –, waits for
//! the answer and for the app at rest where asked, and runs what is due
//! when asked, on the caller's thread.

// A panic in a shell's call loses what its step did not save: every
// failure is a value.
#![cfg_attr(
    not(test),
    deny(
        clippy::unwrap_used,
        clippy::expect_used,
        clippy::panic,
        clippy::indexing_slicing
    )
)]

/// The schema's Rust typed layer, written by the build from the core's
/// source and the translation files: the views, the results and the errors
/// as Rust values read from their bytes (`<View>::from_bytes`,
/// `ErrorMessage`, `PhraseMessage`), the events as the bytes they are
/// emitted as (`<model>_event`), `ViewKind`, and `TextPhrase::text`, which
/// words a phrase with the app's tables.
#[allow(
    dead_code,
    clippy::large_enum_variant,
    reason = "the generated layer: all a shell may read and send, as the app holds it"
)]
pub mod layer {
    include!(concat!(env!("OUT_DIR"), "/layer.rs"));
    include!(concat!(env!("OUT_DIR"), "/text_phrase.rs"));
}

mod start_failed;

use std::collections::HashMap;
use std::fmt;
use std::sync::{Arc, Mutex, PoisonError};

use app_wiring::flat::FlatError;
use app_wiring::i18n::Phrase;
#[cfg(any(test, feature = "test_support"))]
use app_wiring::runtime::ReceivedEvent;
use app_wiring::runtime::{
    Pulled, ShellBytes, ShellCapabilities, ShellRuntime, StaleViews, ViewDigest, block_on,
};

use layer::{
    AppConstants, ErrorMessage, OpenAnswer, OpenOutcome, OpenView, PhraseMessage, ProcessingError,
    TextPhrase, shell_open,
};

pub use start_failed::{StartFailed, instruction_phrase};

/// What the core answered in the place of doing what a shell asked, read
/// from its bytes.
#[derive(Debug, Clone, PartialEq)]
pub enum CoreError {
    /// An event the core refused for a reason the user can answer: its
    /// error, and the phrase to show where they acted.
    Refused {
        error: ProcessingError,
        phrase: TextPhrase,
    },
    /// Anything else the core answered: a bug, or the outside failing (the
    /// store) – its error, and the core's text of it, which a shell shows.
    Failed {
        error: ProcessingError,
        message: String,
    },
    /// Bytes this build cannot read: a newer core's, or malformed ones.
    Unreadable(FlatError),
}

/// What a user may read: a refusal's phrase in English, the source language
/// (a shell that knows the user's language words the phrase itself), the
/// core's text of a failure – never an error's `Debug`.
impl fmt::Display for CoreError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            CoreError::Refused { phrase, .. } => {
                formatter.write_str(&phrase.text(app_wiring::i18n::Language::ENGLISH))
            }
            CoreError::Failed { message, .. } => formatter.write_str(message),
            CoreError::Unreadable(error) => write!(formatter, "unreadable: {error}"),
        }
    }
}

impl std::error::Error for CoreError {}

/// An event emitted: numbered in the order emitted, its command called on
/// a thread of the runtime's; [`Self::answered`] waits for its change.
pub struct Answer(app_wiring::runtime::Answer<Answered>);

impl Answer {
    /// Blocks until the event's change was made.
    ///
    /// # Errors
    /// `Refused` with the phrase to show for a refusal the user can answer
    /// – an argument its type's validating function refused among them –,
    /// `Failed` for any other error, `Unreadable` for an answer this build
    /// cannot read.
    pub fn answered(&self) -> Result<(), CoreError> {
        block_on(self.0.answered()).map_err(|Answered(error)| error)
    }
}

/// The core's error as a change's answer hands it on: read as every shell
/// reads it.
#[derive(Clone)]
struct Answered(CoreError);

impl From<app_wiring::api::runtime_api::ProcessingError> for Answered {
    fn from(error: app_wiring::api::runtime_api::ProcessingError) -> Self {
        Self(answered(
            &error.to_flat(),
            app_wiring::i18n::refusal(&error),
        ))
    }
}

/// Tests only: a scenario that must place two events' processing by hand.
/// An event stamped: numbered in the order stamped, its command's change
/// made by [`Client::process`] – on any thread. Dropped unmade, it lets the
/// next one of its order go.
#[cfg(any(test, feature = "test_support"))]
pub struct Received(ReceivedEvent);

/// A view's bytes as last pulled, and their digest.
struct Held {
    bytes: Vec<u8>,
    digest: ViewDigest,
}

/// The core as a Rust shell holds it: the runtime it built, the views it
/// pulled.
pub struct Client<Capabilities: ShellCapabilities> {
    shell: ShellRuntime<Capabilities>,
    /// Each view pulled, by its kind and the bytes of its arguments.
    views: Mutex<HashMap<(u16, Vec<u8>), Held>>,
}

impl<Capabilities: ShellCapabilities> Client<Capabilities> {
    /// The client of a shell's runtime, answered its open as every shell
    /// is: the app's constants, and the views `views` names pulled – each
    /// held with its digest, which its first pull sends. Every step's stale
    /// views, and the errors no domain code handled, go to `listener`.
    ///
    /// # Errors
    /// The failed open's error and its text (a view named that cannot be
    /// pulled); `Unreadable` for an answer this build cannot read.
    pub fn open(
        shell: ShellRuntime<Capabilities>,
        listener: StaleViews,
        views: Vec<OpenView>,
    ) -> Result<(Self, AppConstants), CoreError> {
        let answer = shell.open_answer(&shell_open::views(views.clone()));
        let (Ok(bytes) | Err(bytes)) = &answer;
        let OpenAnswer { constants, outcome } =
            OpenAnswer::from_bytes(bytes).map_err(CoreError::Unreadable)?;
        let opened = match outcome {
            OpenOutcome::Opened { views } => views,
            OpenOutcome::Failed { error, message, .. } => {
                return Err(CoreError::Failed { error, message });
            }
        };
        let held = views
            .into_iter()
            .zip(opened)
            .map(|(named, opened)| {
                let held = Held {
                    bytes: opened.bytes,
                    digest: opened.digest,
                };
                ((named.kind, named.args), held)
            })
            .collect();
        shell.register_listener(Arc::new(listener));
        let client = Self {
            shell,
            views: Mutex::new(held),
        };
        Ok((client, constants))
    }

    /// Reports the start, once, as every shell does – the start's command
    /// with all it leads to, on a thread of the runtime's – and returns once
    /// the app is at rest; a second call does nothing. What fails is told
    /// as an unhandled error.
    pub fn start(&self) {
        self.shell.start();
        self.shell.wait_until_at_rest();
    }

    /// The app leaves the foreground: what the jobs owe runs and the state
    /// is written before this returns, on the caller's thread. What fails is
    /// told as an unhandled error.
    pub fn background(&self) {
        self.shell.background();
    }

    /// Runs what is due now on the commands' clock, on the caller's thread
    /// – the app state's save too, when its pace lets it. A run that failed
    /// is told as an unhandled error.
    pub fn run_due_jobs(&self) {
        self.shell.run_due_jobs_now();
    }

    /// Processes `event`: emitted ([`Self::emit`]), its answer waited for,
    /// then the app at rest – everything its change asked for ran. The
    /// blocking all-in-one, the bytes twin of the runtime's `process_event`.
    ///
    /// # Errors
    /// The change's answer ([`Answer::answered`]). An error of what the
    /// change asked for is told as an unhandled error.
    pub fn process_event(&self, event: &[u8]) -> Result<(), CoreError> {
        let answer = self.emit(event).answered();
        self.shell.wait_until_at_rest();
        answer
    }

    /// Emits `event` – an `EventMessage`, as the layer's `<model>_event`
    /// write it – as every shell does: received and numbered before this
    /// returns, its command called on a thread of the runtime's, in its
    /// turn – an ordered one waits for those emitted before it on its key.
    /// Bytes that are no event, or an argument its type's validating
    /// function refused, are answered at once; no command is called.
    pub fn emit(&self, event: &[u8]) -> Answer {
        Answer(self.shell.receive_event::<Answered>(event))
    }

    /// Blocks until the app is at rest: every event emitted made its change
    /// and everything the changes asked for ran.
    pub fn wait_until_at_rest(&self) {
        self.shell.wait_until_at_rest();
    }

    /// Tests only: a scenario that must place two events' processing by
    /// hand. `event` received and numbered, nothing run: [`Self::process`]
    /// makes its change.
    ///
    /// # Errors
    /// Bytes that are no event, or an argument its type's validating
    /// function refused, as [`Answer::answered`] reads them.
    #[cfg(any(test, feature = "test_support"))]
    pub fn stamp(&self, event: &[u8]) -> Result<Received, CoreError> {
        self.shell
            .stamp(event)
            .map(Received)
            .map_err(|error| Answered::from(error).0)
    }

    /// Tests only: a scenario that must place two events' processing by
    /// hand. The stamped event's command called, its change made in its
    /// turn, then all it asked for – on the caller's thread.
    ///
    /// # Errors
    /// The command's error, else the first of what its change asked for, as
    /// [`Answer::answered`] reads them.
    #[cfg(any(test, feature = "test_support"))]
    pub fn process(&self, Received(received): Received) -> Result<(), CoreError> {
        self.shell
            .process(received)
            .map_err(|error| Answered::from(error).0)
    }

    /// The view of `kind` (the layer's `ViewKind::<View>.value()`) with the
    /// bytes of its arguments (the layer's `view_args`; none for a view
    /// without parameters), read by `read` (`<View>::from_bytes`,
    /// `View_<View>::from_bytes`). It is pulled with the digest of the bytes
    /// last pulled for it; when they are unchanged, those are read again.
    pub fn view<T>(
        &self,
        kind: u16,
        args: &[u8],
        read: impl FnOnce(&[u8]) -> Result<T, FlatError>,
    ) -> Result<T, CoreError> {
        let mut views = self.views.lock().unwrap_or_else(PoisonError::into_inner);
        let key = (kind, args.to_vec());
        let held = views.get(&key).map(|view| view.digest);
        match self.shell.pull_view(kind, args, held) {
            Ok(Pulled::Unchanged) => {}
            Ok(Pulled::Changed { bytes, digest }) => {
                let bytes = bytes.as_slice().to_vec();
                views.insert(key.clone(), Held { bytes, digest });
            }
            Err(error) => return Err(failed(&error)),
        }
        // Unchanged only ever answers a digest sent, so the bytes are held.
        let view = views
            .get(&key)
            .ok_or_else(|| CoreError::Unreadable(FlatError::missing("the view's bytes held")))?;
        read(&view.bytes).map_err(CoreError::Unreadable)
    }

    /// The answer to `query` – a `QueryMessage`, as the layer's
    /// `<model>_queries` write it –, read by `read`
    /// (`<Model>QueryOutcome_<Query>::from_bytes`).
    pub fn query<T>(
        &self,
        query: &[u8],
        read: impl FnOnce(&[u8]) -> Result<T, FlatError>,
    ) -> Result<T, CoreError> {
        let answer = self
            .shell
            .query_bytes(query)
            .map_err(|error| failed(&error))?;
        read(answer.as_slice()).map_err(CoreError::Unreadable)
    }
}

/// A shell function's answer as the layer's `ShellFns` takes it: the
/// result's bytes, or the core's error read through its bytes, as every
/// shell reads it. A Rust shell calls the core's dispatcher on its own
/// thread – no runtime, no lock – and makes its shell functions over it:
/// `ShellFns(|kind, args: &[u8]| shell_call(runtime_api::call_shell_fn(kind, args)))`
/// (every app has the dispatcher – one without shell functions answers
/// every kind as no function's –; the layer writes `ShellFns` once the app
/// has a shell function).
///
/// # Errors
/// `Failed` with the core's error and its text – an argument refused, the
/// function's own error –; `Unreadable` for bytes this build cannot read.
pub fn shell_call(
    answer: Result<Vec<u8>, app_wiring::api::runtime_api::ProcessingError>,
) -> Result<Vec<u8>, CoreError> {
    answer.map_err(|error| match ErrorMessage::from_bytes(&error.to_flat()) {
        Ok(ErrorMessage { error, message }) => CoreError::Failed { error, message },
        Err(unreadable) => CoreError::Unreadable(unreadable),
    })
}

/// The error the core handed as bytes (an `ErrorMessage`), no refusal.
fn failed(error: &ShellBytes) -> CoreError {
    answered(error.as_slice(), None)
}

/// The error the core handed as bytes (an `ErrorMessage`) and, for a
/// refusal the user can answer, the phrase to show, as it crosses (a
/// `PhraseMessage`).
fn answered(error: &[u8], phrase: Option<Phrase>) -> CoreError {
    let ErrorMessage { error, message } = match ErrorMessage::from_bytes(error) {
        Ok(read) => read,
        Err(unreadable) => return CoreError::Unreadable(unreadable),
    };
    let Some(phrase) = phrase else {
        return CoreError::Failed { error, message };
    };
    match PhraseMessage::from_bytes(&app_wiring::i18n::to_flat(&phrase)) {
        Ok(message) => CoreError::Refused {
            error,
            phrase: message.phrase,
        },
        Err(unreadable) => CoreError::Unreadable(unreadable),
    }
}

// >>> sample
// The sample's refusal: `just remove-sample` removes these tests with it.
#[cfg(test)]
mod tests {
    use super::CoreError;
    use crate::layer::{ProcessingError, TextPhrase};

    // Scenario: a refused blank title is shown as its phrase in English, not
    // as the error's Debug.
    #[test]
    fn a_refusal_is_shown_as_its_phrase() {
        let refused = CoreError::Refused {
            error: ProcessingError::RefusedArgument {
                field: "TodoModel::add.title (TodoTitle)".to_string(),
                reason: "the title is empty".to_string(),
            },
            phrase: TextPhrase::TitleEmpty,
        };
        assert_eq!(
            refused.to_string(),
            TextPhrase::TitleEmpty.text(app_wiring::i18n::Language::ENGLISH)
        );
        assert!(!refused.to_string().contains("RefusedArgument"));
    }
}
// <<< sample
