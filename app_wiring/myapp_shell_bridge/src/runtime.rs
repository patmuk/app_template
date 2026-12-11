//! [`NativeRuntime`], the runtime every shell holds through Amboss's native
//! transport: the shared runtime (`app_wiring::runtime::ShellRuntime`) as
//! `amboss_shell_ffi`'s [`BytesRuntime`]. What crosses is bytes the schema
//! describes – the open's answer, an event emitted, a view pulled, a query
//! asked – and the kinds of the views a step made stale, as the `u16` a pull
//! names them by; and, without a runtime, a shell function's call.

use std::future::Future;
use std::num::NonZeroU8;
use std::sync::Arc;

use amboss_capabilities::clock::SystemClock;
use amboss_capabilities::persistence::{ReserveSize, SqlitePersistence};
use amboss_shell_ffi::{BytesRuntime, EmitRefusal, RuntimeListener, ShellOpening};
use app_wiring::api::runtime_api::{self, ProcessingError, UpdatedModelsFlag};
use app_wiring::api::shell_api::capabilities::AppCapabilitiesImpl;
use app_wiring::runtime::{
    OpenFailed, Pulled, ShellBytes, ShellListener, ShellRuntime, ViewDigest, failed_open_answer,
    panicked, stale_view_kinds, store_failed,
};

use crate::refusal::Refusal;

/// The device's capabilities: the app's store, SQLite in a file of the
/// app's own, and the system's clock.
pub type PlatformCapabilities = AppCapabilitiesImpl<SqlitePersistence, SystemClock>;

/// The space kept free beside the database, given up when the storage is
/// full so the last changes still land.
const RESERVE: ReserveSize = ReserveSize::mebibytes(NonZeroU8::MIN);

/// The Rust core as a shell holds it: commands in, stale notices out (the
/// listener), views pulled. Opened once per process – answered with the
/// app's constants and the first screen's views –; the listener registered,
/// then `start` brings it to life.
pub struct NativeRuntime {
    shell: ShellRuntime<PlatformCapabilities>,
}

/// The shell's listener as the runtime's: each step's flags as the kinds
/// of the views they made stale.
struct StaleKinds(Arc<dyn RuntimeListener>);

impl ShellListener for StaleKinds {
    fn models_updated(&self, flags: &[UpdatedModelsFlag]) {
        let kinds = stale_view_kinds(flags);
        if !kinds.is_empty() {
            self.0.views_stale(&kinds);
        }
    }

    fn unhandled_error(&self, message: String) {
        self.0.unhandled_error(&message);
    }
}

impl BytesRuntime for NativeRuntime {
    /// Reads the shell's open message (`app_core`'s `Open`, as the typed
    /// layer's `ShellOpen.message` writes it), loads the app state from the
    /// SQLite file at its `db_path` (created when missing), activates the
    /// runtime and answers with the app's constants and the views `views`
    /// names (the typed layer's `ShellOpen.views`), pulled. A message the
    /// core cannot read, a store that does not open, a state that does not
    /// load or a view that cannot be pulled is a failed open, answered with
    /// the constants, why (`OpenFailure`, read off what failed – never the
    /// shell's guess) and the error – its text is what the start-failed
    /// screen shows and copies; where it happened goes to the log.
    fn open(message: &[u8], views: &[u8]) -> ShellOpening<Self> {
        app_wiring::logging::install();
        let shell = match opened(message) {
            Ok(shell) => shell,
            Err(failed) => {
                log::error!("{}", failed.error);
                return ShellOpening::Failed {
                    answer: failed_open_answer(failed),
                };
            }
        };
        match shell.open_answer(views) {
            Ok(answer) => ShellOpening::Opened {
                runtime: Self { shell },
                answer,
            },
            // Logged with its error by the shared runtime.
            Err(answer) => ShellOpening::Failed { answer },
        }
    }

    /// An open that panicked – a bug: its answer says so, with the panic's
    /// text to report.
    fn panicked_open(message: &str) -> Vec<u8> {
        log::error!("the app's open panicked: {message}");
        failed_open_answer(panicked(message))
    }

    fn listen(&self, listener: Arc<dyn RuntimeListener>) {
        self.shell
            .register_listener(Arc::new(StaleKinds(listener)) as Arc<dyn ShellListener>);
    }

    fn start(&self) {
        self.shell.start();
    }

    fn resume(&self) {
        self.shell.resume();
    }

    fn background(&self) {
        self.shell.background();
    }

    /// The event's command is called on a thread of its own and wakes the
    /// answer when its change is made: the transport's waker drives the
    /// future.
    fn receive_event(
        &self,
        event_bytes: &[u8],
    ) -> impl Future<Output = Result<(), EmitRefusal>> + Send + 'static {
        let answer = self.shell.receive_event::<Refusal>(event_bytes);
        async move { answer.answered().await.map_err(|Refusal(refusal)| refusal) }
    }

    fn pull(&self, kind: u16, args: &[u8], held: Option<ViewDigest>) -> Result<Pulled, ShellBytes> {
        self.shell.pull_view(kind, args, held)
    }

    fn query(&self, query: &[u8]) -> Result<ShellBytes, ShellBytes> {
        self.shell.query_bytes(query)
    }

    /// A shell function (`#[amboss::shell_fn]`), on the caller's thread: no
    /// runtime, no lock; its result's bytes lent to `take`. An app without
    /// one has the dispatcher too, which answers every kind as no
    /// function's.
    fn call<T>(
        kind: u16,
        args: &[u8],
        take: impl FnOnce(&[u8]) -> T,
    ) -> Result<T, amboss_shell_ffi::CallRefusal> {
        runtime_api::call_shell_fn_with(kind, args, take)
            .map_err(|error| amboss_shell_ffi::CallRefusal::Failed(error.to_flat()))
    }
}

/// The open message read and the app state at its `db_path` loaded, the
/// runtime activated; why not – the message the shell's mistake, the
/// store's or the load's reason as Amboss reads it off the failure.
fn opened(
    message: &[u8],
) -> Result<ShellRuntime<PlatformCapabilities>, OpenFailed<ProcessingError>> {
    let db_path = runtime_api::open_from_flat(message)
        .map_err(OpenFailed::shell_mistake)?
        .db_path;
    let persistence =
        SqlitePersistence::with_reserve(&db_path, RESERVE).map_err(|error| store_failed(&error))?;
    ShellRuntime::new(PlatformCapabilities::new(persistence, SystemClock))
}
