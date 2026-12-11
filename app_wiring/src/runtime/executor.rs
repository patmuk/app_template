use std::ops::Deref;
use std::sync::Arc;

use amboss_capabilities::clock::ClockEffects;

pub use amboss_core::{CoreCapabilities, JobKey, OpenFailed, OpenFailure};
pub use amboss_runtime::{
    AppStart, JobsRan, MigrationFailure, ModelUpdatePublisher, NoPublisher, PERSISTENCE_PACE,
    Received, block_on, panicked, store_failed,
};

use super::start::start_command;
use crate::api::runtime_api::{
    AppCapabilities, AppCore, AppState, Events, ModelKind, ProcessQueryRuntime, ProcessingError,
    UpdatedModelsFlag,
};

/// This app's runtime: the Amboss runtime (everything it does is reached
/// through `Deref`) plus which command each of the app's facts fires and
/// what the runtime does around it. Only [`LoadedRuntime::activate`] makes
/// one: no event runs before the shell activated the runtime.
pub struct RuntimeExecutor<Capabilities: CoreCapabilities<AppCore>> {
    runtime: Arc<amboss_runtime::Runtime<AppCore, Capabilities>>,
}

impl<Capabilities: CoreCapabilities<AppCore>> Deref for RuntimeExecutor<Capabilities> {
    type Target = amboss_runtime::Runtime<AppCore, Capabilities>;

    fn deref(&self) -> &Self::Target {
        &self.runtime
    }
}

/// A runtime whose persisted state is loaded but which runs no event yet.
/// [`Self::activate`] turns it into a [`RuntimeExecutor`] plus the
/// [`AppStart`] the shell reports through
/// [`RuntimeExecutor::report_app_start`].
pub struct LoadedRuntime<Capabilities: CoreCapabilities<AppCore>> {
    runtime: amboss_runtime::LoadedRuntime<AppCore, Capabilities>,
}

impl<Capabilities: CoreCapabilities<AppCore>> LoadedRuntime<Capabilities> {
    /// Applies the app's migrations ([`migrate`]) and loads the persisted
    /// state.
    ///
    /// # Errors
    /// Why the state did not load – the store's, the migrations' reason
    /// ([`OpenFailure`]) – beside the error that says so.
    pub fn new(capabilities: Capabilities) -> Result<Self, OpenFailed<ProcessingError>> {
        Self::configured(capabilities, |config| config)
    }

    /// As [`Self::new`], the runtime's configuration changed first – a
    /// test's clock for the saving's pace (`with_clock`).
    ///
    /// # Errors
    /// As [`Self::new`].
    pub fn configured(
        capabilities: Capabilities,
        configure: impl FnOnce(amboss_runtime::RuntimeConfig) -> amboss_runtime::RuntimeConfig,
    ) -> Result<Self, OpenFailed<ProcessingError>> {
        let config = configure(amboss_runtime::RuntimeConfig::new(migrate));
        let runtime = amboss_runtime::LoadedRuntime::new(config, capabilities)?;
        Ok(Self { runtime })
    }

    /// The runtime takes events from here on – and the start fact, still
    /// unreported: the shell reports it once its UI can take the start's
    /// work.
    pub fn activate(self) -> (RuntimeExecutor<Capabilities>, AppStart) {
        let (runtime, app_start) = self.runtime.activate();
        (
            RuntimeExecutor {
                runtime: Arc::new(runtime),
            },
            app_start,
        )
    }
}

impl<Capabilities: CoreCapabilities<AppCore>> RuntimeExecutor<Capabilities> {
    /// Reports the start fact, once (`AppStart` is moved in): the start's
    /// command with all it leads to, one published step each.
    pub async fn report_app_start(
        &self,
        app_start: AppStart,
        publisher: &impl ModelUpdatePublisher<AppCore>,
    ) -> Result<Vec<UpdatedModelsFlag>, ProcessingError> {
        self.runtime
            .report_start(app_start, start_command(), publisher)
            .await
    }

    /// Reports that the app left the foreground: what the jobs owe is run
    /// now on the caller's thread, the state written, and the jobs pause
    /// until the return (nothing of the app works in the background).
    /// The flush comes before the pause: paused, the jobs write nothing.
    pub fn report_app_backgrounded(
        &self,
        publisher: &impl ModelUpdatePublisher<AppCore>,
    ) -> Result<bool, ProcessingError> {
        let _still_named = self.runtime.flush_jobs(publisher);
        self.runtime.pause_jobs();
        self.runtime.flush_persistence_now()
    }

    /// Reports that the app came back to the foreground: the jobs go on.
    pub fn report_app_resume(&self) {
        self.runtime.resume_jobs();
    }
}

impl<Capabilities> RuntimeExecutor<Capabilities>
where
    Capabilities: CoreCapabilities<AppCore> + AppCapabilities,
{
    /// Runs what is due now on the commands' clock, on the caller's thread
    /// – the app state too, when its pace lets it. For a shell without the
    /// job thread: the CLI, the integration harness.
    pub fn run_due_jobs_now(
        &self,
        publisher: &impl ModelUpdatePublisher<AppCore>,
    ) -> JobsRan<AppCore> {
        let now_ms = self
            .runtime
            .capabilities
            .as_app_capabilities()
            .clock_effects
            .read()
            .now_ms();
        self.runtime.run_due_jobs(now_ms, publisher)
    }
}

impl<Capabilities> RuntimeExecutor<Capabilities>
where
    Capabilities: CoreCapabilities<AppCore> + AppCapabilities + 'static,
{
    /// Starts the jobs' thread: from now on what the models name as due –
    /// the app state's write among it – runs when its time came on the
    /// commands' clock. `on_failed_run` hears every run that ended with
    /// errors. Once per runtime.
    pub fn start_jobs<P, F>(&self, publisher: P, on_failed_run: F) -> std::io::Result<()>
    where
        P: ModelUpdatePublisher<AppCore> + Send + Sync + 'static,
        F: Fn(JobKey, &[ProcessingError]) + Send + Sync + 'static,
    {
        // The capabilities only: the thread ends with the runtime, which a
        // handle on the executor would keep alive.
        let capabilities = Arc::clone(&self.runtime.capabilities);
        self.runtime.start_jobs(
            move || {
                capabilities
                    .as_app_capabilities()
                    .clock_effects
                    .read()
                    .now_ms()
            },
            publisher,
            on_failed_run,
        )
    }

    /// From now on a model a panicking step poisoned, reloaded from the
    /// database, gets back what the start put into its ephemeral fields
    /// ([`recovery_commands`]). Once per runtime.
    pub fn plan_recovery<P>(&self, publisher: P)
    where
        P: ModelUpdatePublisher<AppCore> + Send + Sync + 'static,
    {
        self.runtime
            .on_models_recovered(recovery_commands, publisher);
    }
}

/// The app's migrations ([`migrations::runner`]), run at the load; why
/// they did not run is the open's reason – a state a newer build migrated,
/// SQLite's error, migrations that do not apply.
fn migrate(connection: &mut rusqlite::Connection) -> Result<(), MigrationFailure> {
    amboss_runtime::run_refinery(&migrations::runner(), connection)
}

/// Which commands put back what the start put into a reloaded model's
/// ephemeral fields: a row per model whose start fills one. None does yet.
fn recovery_commands(_reloaded: &[ModelKind]) -> Vec<Events> {
    Vec::new()
}

impl<Capabilities> ProcessQueryRuntime for RuntimeExecutor<Capabilities>
where
    Capabilities: CoreCapabilities<AppCore> + AppCapabilities,
{
    type Capabilities = Capabilities;

    fn app_state(&self) -> &AppState {
        &self.runtime.app_state
    }

    fn capabilities(&self) -> &Capabilities {
        &self.runtime.capabilities
    }
}
