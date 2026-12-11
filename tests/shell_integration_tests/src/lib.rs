//! The real core on the real runtime, through `app_wiring`, with the
//! outside played by Amboss's mocks: an app's store that outlives a
//! restart, clocks that stand until a scenario moves them (the commands'
//! and the runtime's, which paces the saving, together). Like every shell
//! the harness speaks bytes to the core (`rust_shell_client`): it emits
//! events the schema's typed layer writes and reads views and errors
//! with it. Its events run on the runtime's threads, as a device's; the
//! harness waits for their answers and for the app at rest, never by the
//! clock. No job thread: after each event the harness runs what is due
//! itself. An error no domain code handled fails the scenario. Scenarios
//! assert through views and the stale notices, never through a model's
//! method.

use std::sync::Arc;
use std::sync::atomic::{AtomicI64, AtomicU64, Ordering};
use std::time::{Duration, Instant};

use amboss_capabilities::clock::ClockEffects;
use amboss_capabilities::persistence::FailingPersistence;
use app_wiring::api::shell_api::capabilities::AppCapabilitiesImpl;
use app_wiring::runtime::{LoadedRuntime, ShellRuntime, StaleViews};
use parking_lot::Mutex;
use rust_shell_client::layer::AppConstants;
use rust_shell_client::{Answer, Client, CoreError, Received};

/// The instant every scenario starts at (2026-09-21, UTC).
pub const START_MS: i64 = 1_790_000_000_000;

/// The clock the commands read: it stands still until the scenario moves
/// it. A clone is the same clock.
#[derive(Debug, Clone)]
pub struct TestClock(Arc<AtomicI64>);

impl Default for TestClock {
    fn default() -> Self {
        Self(Arc::new(AtomicI64::new(START_MS)))
    }
}

impl TestClock {
    pub fn advance(&self, ms: i64) {
        self.0.fetch_add(ms, Ordering::SeqCst);
    }
}

impl ClockEffects for TestClock {
    fn now_ms(&self) -> i64 {
        self.0.load(Ordering::SeqCst)
    }

    fn utc_offset_seconds(&self, _at_ms: i64) -> i32 {
        0
    }
}

/// The capabilities in the order the generator takes them: the effects as
/// listed in `app_core/src/api/mod.rs`. The store is SQLite in memory
/// that every clone of it shares – what outlives a restart.
pub type TestCapabilities = AppCapabilitiesImpl<FailingPersistence, TestClock>;

/// One app, started: its client over its store, the app's constants its
/// open was answered with, the clock its commands read, the views its
/// shell was told stale and the errors no domain code handled.
pub struct TestApp {
    pub client: Client<TestCapabilities>,
    pub constants: AppConstants,
    pub store: FailingPersistence,
    clock: TestClock,
    /// The views made stale, by the `u16` a pull names them by.
    stale: Arc<Mutex<Vec<u16>>>,
    /// The errors no domain code handled, by their text.
    unhandled: Arc<Mutex<Vec<String>>>,
    /// How far the runtime's clock moved on since the start.
    runtime_clock_moved_ms: Arc<AtomicU64>,
}

impl TestApp {
    /// A first start, on an empty store.
    pub fn started() -> Result<Self, String> {
        Self::started_over(FailingPersistence::new())
    }

    /// The app started again over what its store holds – after a kill:
    /// what was not written is gone.
    pub fn restarted(self) -> Result<Self, String> {
        let store = self.store.clone();
        drop(self);
        Self::started_over(store)
    }

    fn started_over(store: FailingPersistence) -> Result<Self, String> {
        let clock = TestClock::default();
        let capabilities = TestCapabilities::new(store.clone(), clock.clone());
        let runtime_clock_moved_ms = Arc::new(AtomicU64::new(0));
        let moved = Arc::clone(&runtime_clock_moved_ms);
        let started_at = Instant::now();
        let loaded = LoadedRuntime::configured(capabilities, |config| {
            config.with_clock(move || {
                started_at + Duration::from_millis(moved.load(Ordering::SeqCst))
            })
        })
        .map_err(|failed| failed.error.to_string())?;
        let stale = Arc::new(Mutex::new(Vec::new()));
        let heard = Arc::clone(&stale);
        let unhandled = Arc::new(Mutex::new(Vec::new()));
        let told = Arc::clone(&unhandled);
        let listener = StaleViews::told_to(move |kinds| heard.lock().extend_from_slice(kinds))
            .with_unhandled_told_to(move |message| told.lock().push(message.to_string()));
        let (client, constants) = Client::open(
            ShellRuntime::without_job_thread(loaded),
            listener,
            Vec::new(),
        )
        .map_err(|error| error.to_string())?;
        client.start();
        client.run_due_jobs();
        let app = Self {
            client,
            constants,
            store,
            clock,
            stale,
            unhandled,
            runtime_clock_moved_ms,
        };
        app.handled()?;
        Ok(app)
    }

    /// Nothing went unhandled since the last look; else the errors' text.
    fn handled(&self) -> Result<(), String> {
        let unhandled = std::mem::take(&mut *self.unhandled.lock());
        if unhandled.is_empty() {
            Ok(())
        } else {
            Err(format!("errors no domain code handled: {unhandled:?}"))
        }
    }

    /// Fails the scenario on an error no domain code handled: a bug.
    fn assert_handled(&self) {
        if let Err(unhandled) = self.handled() {
            panic!("{unhandled}");
        }
    }

    /// The views made stale since the last take, by the `u16` a pull names
    /// them by (`ViewKind::<View>.value()`).
    pub fn take_stale(&self) -> Vec<u16> {
        std::mem::take(&mut *self.stale.lock())
    }

    /// The event (its bytes, as the typed layer writes them) emitted as a
    /// device emits it, its answer and the app at rest – its change made
    /// with all it leads to –, then what is due now.
    pub fn process(&self, event: &[u8]) -> Result<(), CoreError> {
        let processed = self.client.process_event(event);
        self.client.run_due_jobs();
        self.assert_handled();
        processed
    }

    /// The events emitted one after the other as a device emits them – each
    /// numbered at once, its command called on a thread of the runtime's –,
    /// none waited for in between; then their answers, the app at rest and
    /// what is due. Each answered as it would be alone.
    pub fn process_emitted_at_once(&self, events: &[Vec<u8>]) -> Vec<Result<(), CoreError>> {
        let answers: Vec<Answer> = events.iter().map(|event| self.client.emit(event)).collect();
        let answered = answers.iter().map(Answer::answered).collect();
        self.client.wait_until_at_rest();
        self.client.run_due_jobs();
        self.assert_handled();
        answered
    }

    /// The app leaves the foreground: everything is written.
    pub fn background(&self) -> Result<(), String> {
        self.client.background();
        self.handled()
    }

    /// Two events stamped one after the other, as two taps of the user;
    /// their changes made at once by hand, the second's begun first. Then
    /// what is due. Each answered as it would be alone.
    pub fn process_stamped_together(
        &self,
        first: &[u8],
        second: &[u8],
    ) -> [Result<(), CoreError>; 2] {
        let first = self.client.stamp(first);
        let second = self.client.stamp(second);
        let made = |received: Result<Received, CoreError>| {
            received.and_then(|received| self.client.process(received))
        };
        let answers = std::thread::scope(|scope| {
            let second = scope.spawn(|| made(second));
            let first = made(first);
            [
                first,
                second
                    .join()
                    .unwrap_or_else(|panic| std::panic::resume_unwind(panic)),
            ]
        });
        self.client.run_due_jobs();
        self.assert_handled();
        answers
    }

    /// The clocks moved on – the commands' and the runtime's.
    pub fn advance_clock(&self, ms: i64) {
        self.clock.advance(ms);
        let ms = u64::try_from(ms).expect("a clock that goes on, not back");
        self.runtime_clock_moved_ms.fetch_add(ms, Ordering::SeqCst);
    }

    /// The app in the foreground while time passes: the clocks move on,
    /// what came due runs – the saving when its pace lets it.
    pub fn wait(&self, ms: i64) {
        self.advance_clock(ms);
        self.client.run_due_jobs();
        self.assert_handled();
    }
}
