//! What a Rust shell that speaks bytes – the CLI, the integration tests –
//! takes besides [`super::ShellRuntime`], which it holds as every bridge
//! does: the bound its capabilities meet, a received event as a test holds
//! one, and the listener that tells it the views a step made stale by the
//! `u16` it pulls them by, and the errors no domain code handled. With
//! these it names no type of the core.

use std::sync::Arc;

use amboss_core::CoreCapabilities;
use amboss_runtime::Received;

use super::{ShellListener, stale_view_kinds};
use crate::api::runtime_api::{AppCapabilities, AppCore, UpdatedModelsFlag};

/// The capabilities a shell runs the app's runtime with: the
/// implementations it chose, as the runtime takes them.
pub trait ShellCapabilities: AppCapabilities + CoreCapabilities<AppCore> + 'static {}

impl<Capabilities> ShellCapabilities for Capabilities where
    Capabilities: AppCapabilities + CoreCapabilities<AppCore> + 'static
{
}

/// An event a test stamped (`ShellRuntime::stamp`), received from its
/// bytes and numbered in the order received; `ShellRuntime::process` calls
/// its command. Dropped uncalled, it lets the next one of its order go.
pub type ReceivedEvent = Received<AppCore>;

/// What hears a step's stale views: their kinds.
type StaleListener = dyn Fn(&[u16]) + Send + Sync;

/// What hears an error no domain code handled: its text.
type UnhandledListener = dyn Fn(&str) + Send + Sync;

/// Tells a shell the views each step made stale, by the `u16` it pulls
/// them by (`ViewKind`'s value) – none for a shell that pulls what it shows
/// when it shows it –, and, when asked, the errors no domain code handled
/// (logged either way).
#[derive(Clone, Default)]
pub struct StaleViews {
    stale: Option<Arc<StaleListener>>,
    unhandled: Option<Arc<UnhandledListener>>,
}

impl StaleViews {
    /// Each step's stale views, told to `listener`.
    pub fn told_to(listener: impl Fn(&[u16]) + Send + Sync + 'static) -> Self {
        Self {
            stale: Some(Arc::new(listener)),
            unhandled: None,
        }
    }

    /// Every error no domain code handled – a call's, a follow-up's, a job
    /// run's, the start's – told to `listener` as its text, too.
    #[must_use]
    pub fn with_unhandled_told_to(self, listener: impl Fn(&str) + Send + Sync + 'static) -> Self {
        Self {
            unhandled: Some(Arc::new(listener)),
            ..self
        }
    }
}

impl ShellListener for StaleViews {
    fn models_updated(&self, flags: &[UpdatedModelsFlag]) {
        if let Some(listener) = &self.stale {
            let kinds = stale_view_kinds(flags);
            if !kinds.is_empty() {
                listener(&kinds);
            }
        }
    }

    fn unhandled_error(&self, message: String) {
        if let Some(listener) = &self.unhandled {
            listener(&message);
        }
    }
}
