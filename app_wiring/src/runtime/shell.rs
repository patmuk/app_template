//! What every bridge runs the core with, whatever binds it to its shell:
//! one [`ShellRuntime`] over the executor, generic in its capabilities so
//! a host test runs it on doubles and the app on the device's. A received
//! event's command is called on a thread of its own – an ordered one in
//! its turn – and is answered when its change is made ([`Answer`]); what
//! the change asked for runs on a thread of its own after it. Every step's
//! flags reach the installed [`ShellListener`]; the bridge words them as
//! the views they made stale, and the shell pulls the ones it shows. A
//! bridge only translates: its listener, its error, its view kinds. A
//! shell that speaks bytes is answered its open with the app's constants
//! and its first views ([`ShellRuntime::open_answer`],
//! [`failed_open_answer`]), and emits, pulls and asks in FlatBuffers
//! ([`ShellRuntime::receive_event`], [`ShellRuntime::pull_view`],
//! [`ShellRuntime::query_bytes`]). A shell without the jobs' thread – the
//! CLI, the integration tests – runs the jobs when it asks
//! ([`ShellRuntime::without_job_thread`],
//! [`ShellRuntime::run_due_jobs_now`]) and waits for the app to be at
//! rest ([`ShellRuntime::wait_until_at_rest`]).

use std::future::{self, Future};
use std::pin::Pin;
use std::sync::Arc;
use std::task::{Context, Poll, Waker};

use parking_lot::{Condvar, Mutex, RwLock};

use super::{
    AppStart, CoreCapabilities, LoadedRuntime, OpenFailed, OpenFailure, Received, RuntimeExecutor,
    block_on,
};
use crate::api::runtime_api::{
    AppCapabilities, AppCore, Events, ProcessingError, UpdatedModelsFlag,
};
use amboss_core::{CoreError, CoreFlat};
use amboss_runtime::{ModelUpdatePublisher, Pulled, ShellBytes, ViewDigest};

/// The answer to an open that failed – the message unreadable or refused,
/// the state not loaded, the open panicked –, as a shell reads it (an
/// `OpenAnswer`): the app's constants, why ([`super::OpenFailure`]) and
/// whether opening again may work, the error and its text.
pub fn failed_open_answer(failed: OpenFailed<ProcessingError>) -> Vec<u8> {
    amboss_runtime::failed_open_answer::<AppCore>(failed)
}

/// What the core tells a shell, through its bridge.
pub trait ShellListener: Send + Sync {
    /// A step changed these models: the bridge tells its shell the views
    /// they made stale (its generated `dirty_views`).
    fn models_updated(&self, flags: &[UpdatedModelsFlag]);
    /// A command's calls or a job's run failed and no domain code handled
    /// it: shown in development builds, a bug to fix with a failure path.
    /// Logged here either way.
    fn unhandled_error(&self, message: String);
}

/// The views a step's flags made stale, each by the `u16` a shell that
/// speaks bytes pulls it by (`ViewKind`'s value): what its stale stream
/// sends.
pub fn stale_view_kinds(flags: &[UpdatedModelsFlag]) -> Vec<u16> {
    AppCore::stale_views(flags)
}

/// The listener the publisher reports to: installed once the shell's
/// client exists.
#[derive(Default)]
struct ListenerSlot(RwLock<Option<Arc<dyn ShellListener>>>);

impl ListenerSlot {
    fn install(&self, listener: Arc<dyn ShellListener>) {
        *self.0.write() = Some(listener);
    }

    fn get(&self) -> Option<Arc<dyn ShellListener>> {
        self.0.read().clone()
    }
}

/// Hands every step's flags to the listener.
#[derive(Clone)]
struct Publisher(Arc<ListenerSlot>);

impl Publisher {
    /// An error no domain code handled: logged, and told to the listener.
    fn report_unhandled(&self, what: &str, error: &ProcessingError) {
        log::warn!("{what}: {error}");
        if let Some(listener) = self.0.get() {
            listener.unhandled_error(format!("{what}: {error}"));
        }
    }
}

impl ModelUpdatePublisher<AppCore> for Publisher {
    fn publish(
        &self,
        updated_models_flag: &[UpdatedModelsFlag],
    ) -> impl Future<Output = Result<(), ProcessingError>> + Send {
        if !updated_models_flag.is_empty()
            && let Some(listener) = self.0.get()
        {
            listener.models_updated(updated_models_flag);
        }
        future::ready(Ok(()))
    }
}

/// The runtime a bridge's object delegates to.
pub struct ShellRuntime<Capabilities: AppCapabilities + CoreCapabilities<AppCore>> {
    runtime: Arc<RuntimeExecutor<Capabilities>>,
    listener: Arc<ListenerSlot>,
    app_start: Mutex<Option<AppStart>>,
    /// The threads of its own that run now.
    running: Running,
}

impl<Capabilities> ShellRuntime<Capabilities>
where
    Capabilities: AppCapabilities + CoreCapabilities<AppCore> + 'static,
{
    /// Loads the state, activates the runtime and starts the jobs' thread
    /// (the app state's saving among them). Nothing steps it yet: the jobs
    /// stay paused and the start fact waits for [`Self::start`], so the
    /// views the open's answer holds ([`Self::open_answer`]) stay current
    /// until the shell listens.
    ///
    /// # Errors
    /// Why the state did not load – the store's, the migrations' reason –
    /// beside the error that says so; a jobs' thread that did not start
    /// ([`OpenFailure::Other`]: opening again may work).
    pub fn new(capabilities: Capabilities) -> Result<Self, OpenFailed<ProcessingError>> {
        let listener = Arc::new(ListenerSlot::default());
        let (runtime, app_start) = LoadedRuntime::new(capabilities)?.activate();
        runtime.pause_jobs();
        let reporter = Publisher(Arc::clone(&listener));
        runtime
            .start_jobs(Publisher(Arc::clone(&listener)), move |key, errors| {
                for error in errors {
                    reporter.report_unhandled(&format!("job {}", key.job()), error);
                }
            })
            .map_err(jobs_not_started)?;
        Ok(Self::over(runtime, app_start, listener))
    }

    /// The runtime of a shell without the jobs' thread – the CLI, the
    /// integration tests: activated from `loaded`, and what is due runs
    /// when the shell asks ([`Self::run_due_jobs_now`]). The start waits
    /// for [`Self::start`].
    pub fn without_job_thread(loaded: LoadedRuntime<Capabilities>) -> Self {
        let (runtime, app_start) = loaded.activate();
        Self::over(runtime, app_start, Arc::new(ListenerSlot::default()))
    }

    /// The activated runtime, a model a panicking step poisoned recovered
    /// from now on.
    fn over(
        runtime: RuntimeExecutor<Capabilities>,
        app_start: AppStart,
        listener: Arc<ListenerSlot>,
    ) -> Self {
        runtime.plan_recovery(Publisher(Arc::clone(&listener)));
        Self {
            runtime: Arc::new(runtime),
            listener,
            app_start: Mutex::new(Some(app_start)),
            running: Running::default(),
        }
    }

    fn publisher(&self) -> Publisher {
        Publisher(Arc::clone(&self.listener))
    }

    /// The listener every later step reports to; a second call replaces
    /// the first.
    pub fn register_listener(&self, listener: Arc<dyn ShellListener>) {
        self.listener.install(listener);
    }

    /// The open's answer (an `OpenAnswer`): the app's constants and the
    /// views `views` names (an `OpenViews`, a shell's typed layer's
    /// `ShellOpen.views`), each pulled now with its digest – the bytes a
    /// shell's views start from. A view that cannot be pulled fails the open:
    /// the answer is then the failed open's.
    ///
    /// # Errors
    /// The failed open's answer, with the error and its text, which the log
    /// takes too.
    pub fn open_answer(&self, views: &[u8]) -> Result<Vec<u8>, Vec<u8>> {
        self.runtime.open_answer(views).inspect_err(|_| {
            log::error!(
                "a view the shell named at its open could not be pulled: {}",
                self.not_pulled(views)
            );
        })
    }

    /// Why the views `views` names could not be pulled, for the log: the
    /// failed open's answer holds the error as bytes, so it is found again.
    fn not_pulled(&self, views: &[u8]) -> String {
        let pulled = AppCore::open_views_from_flat(views).and_then(|named| {
            named.iter().try_for_each(|view| {
                self.runtime
                    .capabilities
                    .view_to_flat(view.kind, &view.args, &self.runtime.app_state)
                    .map(drop)
            })
        });
        pulled.map_or_else(|error| error.to_string(), |()| "pulled again".to_string())
    }

    /// Lets the jobs run and reports the start once, on a thread of its
    /// own; a second call does nothing.
    pub fn start(&self) {
        let Some(app_start) = self.app_start.lock().take() else {
            log::info!("start: already reported");
            return;
        };
        self.runtime.resume_jobs();
        let runtime = Arc::clone(&self.runtime);
        let publisher = self.publisher();
        spawn_or_run("app-start", &self.running, move || {
            if let Err(error) = block_on(runtime.report_app_start(app_start, &publisher)) {
                publisher.report_unhandled("app start", &error);
            }
        });
    }

    /// Back in the foreground.
    pub fn resume(&self) {
        self.runtime.report_app_resume();
    }

    /// Leaving the foreground: everything pending is written before this
    /// returns – on the caller's thread, before the system may suspend the
    /// process.
    pub fn background(&self) {
        if let Err(error) = self.runtime.report_app_backgrounded(&self.publisher()) {
            self.publisher()
                .report_unhandled("app backgrounded", &error);
        }
    }

    /// Runs what is due now on the commands' clock, on the caller's thread
    /// – the app state's save too, when its pace lets it; a run that failed
    /// is told as the jobs' thread tells it. For a shell without the jobs'
    /// thread ([`Self::without_job_thread`]) only: never beside it.
    pub fn run_due_jobs_now(&self) {
        let publisher = self.publisher();
        let ran = self.runtime.run_due_jobs_now(&publisher);
        for (key, errors) in &ran.failed {
            for error in errors {
                publisher.report_unhandled(&format!("job {}", key.job()), error);
            }
        }
    }

    /// Blocks until the app is at rest: no thread of this runtime runs –
    /// the start's, an event's command, what a change asked for (its calls,
    /// its follow-ups), a query. What the jobs run is not waited for: a
    /// shell without the jobs' thread runs them itself.
    pub fn wait_until_at_rest(&self) {
        self.running.wait_until_at_rest();
    }

    /// An event a shell emitted, received: numbered before this returns
    /// if its command is ordered; its command is called on a thread of its
    /// own and answered when its change is made, its error included (as
    /// the bridge's `Error`); what the change asked for runs on a thread of
    /// its own after it.
    pub fn receive<Error>(&self, event: Events) -> Answer<Error>
    where
        Error: From<ProcessingError> + Clone + Send + 'static,
    {
        self.run_received(self.runtime.receive(event))
    }

    /// [`Self::receive`] for a shell that speaks bytes: its event as
    /// an `EventMessage`. Bytes that are no event, or an argument its
    /// type's validating function refused, are answered at once with the
    /// error, as the bridge's `Error` like a change's; no command is
    /// called.
    pub fn receive_event<Error>(&self, event_bytes: &[u8]) -> Answer<Error>
    where
        Error: From<ProcessingError> + Clone + Send + 'static,
    {
        match self.runtime.receive_event(event_bytes) {
            Ok(received) => self.run_received(received),
            Err(refused) => Answer::given(Err(Error::from(refused))),
        }
    }

    /// The view of `kind` for a shell that speaks bytes, on the caller's
    /// thread: its bytes and their digest, or nothing when they have the
    /// digest the shell holds (`held`); a pull refused is the error's
    /// bytes. A model met recovering is reloaded, and its reload's stale
    /// notice makes the shell pull again.
    pub fn pull_view(
        &self,
        kind: u16,
        args: &[u8],
        held: Option<ViewDigest>,
    ) -> Result<Pulled, ShellBytes> {
        self.runtime.pull_view(kind, args, held)
    }

    /// A query for a shell that speaks bytes (a `QueryMessage`), on the
    /// caller's thread: its result's bytes, or the error's.
    pub fn query_bytes(&self, query: &[u8]) -> Result<ShellBytes, ShellBytes> {
        self.runtime.query_bytes(query)
    }

    /// A received event's command, called on a thread of its own and
    /// answered.
    fn run_received<Error>(&self, received: Received<AppCore>) -> Answer<Error>
    where
        Error: From<ProcessingError> + Clone + Send + 'static,
    {
        let answer = Answer::default();
        let answering = answer.clone();
        let runtime = Arc::clone(&self.runtime);
        let publisher = self.publisher();
        let running = self.running.clone();
        spawn_or_run("event", &self.running, move || {
            answering
                .answer(own_step(&runtime, publisher, &running, received).map_err(Error::from));
        });
        answer
    }

    /// Tests only: a scenario that must place two events' processing by
    /// hand. The event a shell emitted (an `EventMessage`), received –
    /// numbered on its order key –, nothing run; [`Self::process`] calls
    /// its command.
    ///
    /// # Errors
    /// Bytes that are no event, or an argument its type's validating
    /// function refused.
    #[cfg(any(test, feature = "test_support"))]
    pub fn stamp(&self, event_bytes: &[u8]) -> Result<Received<AppCore>, ProcessingError> {
        self.runtime.receive_event(event_bytes)
    }

    /// Tests only: a scenario that must place two events' processing by
    /// hand. The stamped event's command called in its turn and its outcome
    /// processed, all on the caller's thread.
    ///
    /// # Errors
    /// The command's error, else the first of what its change asked for.
    #[cfg(any(test, feature = "test_support"))]
    pub fn process(&self, received: Received<AppCore>) -> Result<(), ProcessingError> {
        let publisher = self.publisher();
        let changed = block_on(self.runtime.call_command(received, &publisher))?;
        let (_flags, errors) = self.runtime.process_outcome(changed, &publisher);
        errors.into_iter().next().map_or(Ok(()), Err)
    }

    /// A query on the caller's thread, asked once more when the model it
    /// met was recovering: the first ask starts the reload, the second
    /// reads it.
    pub fn query_now<T>(
        &self,
        ask: impl Fn(&RuntimeExecutor<Capabilities>) -> Result<T, ProcessingError>,
    ) -> Result<T, ProcessingError> {
        ask_twice(&self.runtime, ask)
    }

    /// [`Self::query_now`] off the caller's thread.
    pub fn query<T: Send + 'static>(
        &self,
        ask: impl Fn(&RuntimeExecutor<Capabilities>) -> Result<T, ProcessingError> + Send + 'static,
    ) -> Finished<Result<T, ProcessingError>> {
        let runtime = Arc::clone(&self.runtime);
        Finished::spawn("query", &self.running, move || ask_twice(&runtime, ask))
    }
}

/// A jobs' thread that did not start: the open fails, as one opening
/// again may mend ([`OpenFailure::Other`]).
fn jobs_not_started(error: std::io::Error) -> OpenFailed<ProcessingError> {
    let reason = OpenFailure::Other;
    OpenFailed {
        reason,
        error: ProcessingError::not_opened(reason, format!("the jobs did not start: {error}")),
    }
}

/// Asks once more when the model the first ask met was recovering.
fn ask_twice<Capabilities, T>(
    runtime: &RuntimeExecutor<Capabilities>,
    ask: impl Fn(&RuntimeExecutor<Capabilities>) -> Result<T, ProcessingError>,
) -> Result<T, ProcessingError>
where
    Capabilities: CoreCapabilities<AppCore>,
{
    match ask(runtime) {
        Err(ProcessingError::ModelRecovering { .. }) => ask(runtime),
        answer => answer,
    }
}

/// A received event's command, called in its turn and answered; what the
/// change asked for runs on a thread of its own.
fn own_step<Capabilities>(
    runtime: &Arc<RuntimeExecutor<Capabilities>>,
    publisher: Publisher,
    running: &Running,
    received: Received<AppCore>,
) -> Result<(), ProcessingError>
where
    Capabilities: AppCapabilities + CoreCapabilities<AppCore> + 'static,
{
    let changed = block_on(runtime.call_command(received, &publisher))
        .inspect_err(|error| log::info!("event: {error}"))?;
    let calling = Arc::clone(runtime);
    spawn_or_run("calls", running, move || {
        let (_flags, errors) = calling.process_outcome(changed, &publisher);
        for error in errors {
            publisher.report_unhandled("call", &error);
        }
    });
    Ok(())
}

/// The answer to an event's change: [`Self::answered`] resolves once it
/// was made, with its error if it had one; asked again, it answers the
/// same.
pub struct Answer<Error>(Arc<Mutex<AnswerState<Error>>>);

impl<Error> Clone for Answer<Error> {
    fn clone(&self) -> Self {
        Self(Arc::clone(&self.0))
    }
}

impl<Error> Default for Answer<Error> {
    fn default() -> Self {
        Self(Arc::new(Mutex::new(AnswerState {
            answer: None,
            wakers: Vec::new(),
        })))
    }
}

struct AnswerState<Error> {
    answer: Option<Result<(), Error>>,
    wakers: Vec<Waker>,
}

impl<Error: Clone> Answer<Error> {
    /// An answer given already: an event refused before its command was
    /// called (one that could not be read).
    pub fn given(answer: Result<(), Error>) -> Self {
        let given = Self::default();
        given.answer(answer);
        given
    }

    fn answer(&self, answer: Result<(), Error>) {
        let wakers = {
            let mut state = self.0.lock();
            state.answer = Some(answer);
            std::mem::take(&mut state.wakers)
        };
        wakers.into_iter().for_each(Waker::wake);
    }

    /// Resolves once the change was made, with its error if it had one.
    pub async fn answered(&self) -> Result<(), Error> {
        future::poll_fn(|context| {
            let mut state = self.0.lock();
            match &state.answer {
                Some(answer) => Poll::Ready(answer.clone()),
                None => {
                    state.wakers.push(context.waker().clone());
                    Poll::Pending
                }
            }
        })
        .await
    }
}

/// The threads of a [`ShellRuntime`] that run now: each marked before it
/// is spawned and released when its work ended. One a marked thread spawns
/// is marked before that one ends, so the count is never zero between.
#[derive(Clone, Default)]
struct Running(Arc<(Mutex<usize>, Condvar)>);

/// A running thread's mark: released when its work ends.
struct Mark(Running);

impl Running {
    fn mark(&self) -> Mark {
        let (count, _) = &*self.0;
        *count.lock() += 1;
        Mark(self.clone())
    }

    /// Blocks until no marked thread runs.
    fn wait_until_at_rest(&self) {
        let (count, rested) = &*self.0;
        let mut running = count.lock();
        while *running > 0 {
            rested.wait(&mut running);
        }
    }

    #[cfg(test)]
    fn is_at_rest(&self) -> bool {
        *self.0.0.lock() == 0
    }
}

impl Drop for Mark {
    fn drop(&mut self) {
        let (count, rested) = &*self.0.0;
        let mut running = count.lock();
        *running = running.saturating_sub(1);
        if *running == 0 {
            rested.notify_all();
        }
    }
}

/// Runs `work` on a named thread, marked running until it ends; a thread
/// that cannot be spawned runs it here instead, so nothing is lost.
fn spawn_or_run(name: &str, running: &Running, work: impl FnOnce() + Send + 'static) {
    let mark = running.mark();
    let work = move || {
        work();
        drop(mark);
    };
    let work = Arc::new(Mutex::new(Some(work)));
    let run = {
        let work = Arc::clone(&work);
        move || {
            if let Some(work) = work.lock().take() {
                work();
            }
        }
    };
    if let Err(error) = std::thread::Builder::new()
        .name(name.to_string())
        .spawn(run)
    {
        log::error!("the {name} thread did not start ({error}); running here");
        if let Some(work) = work.lock().take() {
            work();
        }
    }
}

/// A result a thread of its own produces; `await` resolves once it did.
pub struct Finished<T>(Arc<Mutex<FinishedState<T>>>);

struct FinishedState<T> {
    result: Option<T>,
    waker: Option<Waker>,
}

impl<T: Send + 'static> Finished<T> {
    fn spawn(name: &str, running: &Running, work: impl FnOnce() -> T + Send + 'static) -> Self {
        let state = Arc::new(Mutex::new(FinishedState {
            result: None,
            waker: None,
        }));
        let done = Arc::clone(&state);
        let finish = move || {
            let result = work();
            let waker = {
                let mut done = done.lock();
                done.result = Some(result);
                done.waker.take()
            };
            if let Some(waker) = waker {
                waker.wake();
            }
        };
        spawn_or_run(name, running, finish);
        Self(state)
    }
}

impl<T> Future for Finished<T> {
    type Output = T;

    fn poll(self: Pin<&mut Self>, context: &mut Context<'_>) -> Poll<T> {
        let mut state = self.0.lock();
        match state.result.take() {
            Some(result) => Poll::Ready(result),
            None => {
                state.waker = Some(context.waker().clone());
                Poll::Pending
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::mpsc;

    use super::{Running, spawn_or_run};

    // Scenario: an event's thread spawns the thread of what its change
    // asked for and ends; the runtime is at rest only once that thread
    // ended too.
    #[test]
    fn at_rest_once_a_thread_and_the_thread_it_spawned_ended() {
        let running = Running::default();
        let (release, released) = mpsc::channel::<()>();
        let (spawned, calls_spawned) = mpsc::channel::<()>();
        let calls_ended = Arc::new(AtomicBool::new(false));
        let ended = Arc::clone(&calls_ended);
        let marking = running.clone();
        spawn_or_run("event", &running, move || {
            spawn_or_run("calls", &marking, move || {
                released.recv().ok();
                ended.store(true, Ordering::SeqCst);
            });
            spawned.send(()).ok();
        });

        calls_spawned.recv().unwrap();
        assert!(!running.is_at_rest(), "the calls' thread still runs");
        release.send(()).unwrap();
        running.wait_until_at_rest();
        assert!(calls_ended.load(Ordering::SeqCst));
        assert!(running.is_at_rest());
    }
}
