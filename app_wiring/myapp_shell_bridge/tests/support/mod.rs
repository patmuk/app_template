//! What the bridge's tests share: the shell's side of the C ABI – the
//! exported `amboss_shell_*` functions called as a shell calls them, each
//! answer heard through its callback –, a runtime opened with the open
//! message of a database file of the test's own and the views it names,
//! the open's answer read.

#![allow(dead_code, reason = "each test file uses a part of what is shared")]

use std::ffi::c_void;
use std::path::{Path, PathBuf};
use std::sync::mpsc;
use std::time::Duration;

use amboss_shell_ffi::c_abi::AmbossShell;
use amboss_shell_ffi::{amboss_shell_bytes_free, status};
use app_wiring::flat::{FlatBuffer, FlatError, FlatTable};
use flatbuffers::FlatBufferBuilder;
use myapp_shell_bridge::{
    amboss_shell_background, amboss_shell_emit, amboss_shell_free, amboss_shell_listen,
    amboss_shell_open, amboss_shell_pull, amboss_shell_query, amboss_shell_resume,
    amboss_shell_start,
};

/// A view's digest as it crosses: its first eight bytes and its last
/// eight, each read big-endian.
pub type Digest = (u64, u64);

/// What a callback was handed: the status, a copy of the bytes (their
/// token given back at once), a pull's digest, an open's handle.
#[derive(Debug)]
pub struct Answer {
    pub status: i32,
    pub bytes: Vec<u8>,
    pub digest: Digest,
    shell: usize,
}

impl Answer {
    /// The bytes handed at `bytes`, copied, and their token given back.
    ///
    /// # Safety
    ///
    /// `bytes` points at `len` bytes the transport handed with `token`, not
    /// given back yet.
    unsafe fn of(
        status: i32,
        bytes: *const u8,
        len: usize,
        token: *mut c_void,
        digest: Digest,
    ) -> Self {
        let bytes = if len == 0 {
            Vec::new()
        } else {
            // SAFETY: the caller's contract: `len` bytes at `bytes`, the
            // test's until the token is given back below.
            unsafe { std::slice::from_raw_parts(bytes, len) }.to_vec()
        };
        // SAFETY: the token the transport handed with them, given back once.
        unsafe { amboss_shell_bytes_free(token) };
        Self {
            status,
            bytes,
            digest,
            shell: 0,
        }
    }

    /// The bytes as the reason they are: UTF-8 text.
    pub fn text(&self) -> String {
        String::from_utf8(self.bytes.clone()).expect("a reason is UTF-8")
    }
}

/// A context for one answer, and where it is heard.
fn context() -> (*mut c_void, mpsc::Receiver<Answer>) {
    let (told, heard) = mpsc::channel::<Answer>();
    (Box::into_raw(Box::new(told)).cast(), heard)
}

/// Takes back the context [`context`] made and tells its answer.
///
/// # Safety
///
/// `context` is a context [`context`] made, not taken back yet.
unsafe fn tell(context: *mut c_void, answer: Answer) {
    // SAFETY: the caller's contract.
    let told = unsafe { Box::from_raw(context.cast::<mpsc::Sender<Answer>>()) };
    let _ = told.send(answer);
}

unsafe extern "C" fn on_done(
    context: *mut c_void,
    status: i32,
    bytes: *const u8,
    len: usize,
    token: *mut c_void,
) {
    // SAFETY: the transport tells each answer once, with the call's context
    // and bytes the test's until their token is given back.
    unsafe { tell(context, Answer::of(status, bytes, len, token, (0, 0))) };
}

unsafe extern "C" fn on_pulled(
    context: *mut c_void,
    status: i32,
    bytes: *const u8,
    len: usize,
    token: *mut c_void,
    high: u64,
    low: u64,
) {
    // SAFETY: as in `on_done`.
    unsafe { tell(context, Answer::of(status, bytes, len, token, (high, low))) };
}

unsafe extern "C" fn on_opened(
    context: *mut c_void,
    status: i32,
    shell: *mut AmbossShell,
    reason: *const u8,
    reason_len: usize,
    reason_token: *mut c_void,
) {
    // SAFETY: as in `on_done`.
    let reason = unsafe { Answer::of(status, reason, reason_len, reason_token, (0, 0)) };
    let answer = Answer {
        shell: shell as usize,
        ..reason
    };
    // SAFETY: as in `on_done`.
    unsafe { tell(context, answer) };
}

unsafe extern "C" fn on_stale(context: *mut c_void, kind: u16) {
    // SAFETY: the listener's context, a `Sender` that `release` alone takes
    // back; a `Sender` may be shared between the threads that call this.
    let told = unsafe { &*context.cast::<mpsc::Sender<u16>>() };
    let _ = told.send(kind);
}

unsafe extern "C" fn on_release(context: *mut c_void) {
    // SAFETY: the listener's context, given back once, after its last use.
    drop(unsafe { Box::from_raw(context.cast::<mpsc::Sender<u16>>()) });
}

/// The answer the callback told, waited for.
fn heard(answers: &mpsc::Receiver<Answer>) -> Answer {
    answers
        .recv_timeout(Duration::from_secs(10))
        .expect("the callback ran")
}

/// `OpenMessage { Open { db_path } }` for the database at `path`, written
/// at the schema's slots as a shell's typed layer writes it
/// (`ShellOpen.message`).
pub fn open_message(path: &Path) -> Vec<u8> {
    let mut fbb = FlatBufferBuilder::new();
    let db_path = fbb.create_string(&path.display().to_string());
    let start = fbb.start_table();
    fbb.push_slot_always(4, db_path);
    let open = fbb.end_table(start);
    let start = fbb.start_table();
    fbb.push_slot_always(4, open);
    let root = fbb.end_table(start);
    fbb.finish_minimal(root);
    fbb.finished_data().to_vec()
}

/// `OpenViews { views: [OpenView { kind, args }] }` naming each view as a
/// pull names it, written at the schema's slots as a shell's typed layer
/// writes it (`ShellOpen.views`).
pub fn open_views(views: &[(u16, &[u8])]) -> Vec<u8> {
    let mut fbb = FlatBufferBuilder::new();
    let named: Vec<_> = views
        .iter()
        .map(|(kind, args)| {
            let args = fbb.create_vector(args);
            let start = fbb.start_table();
            fbb.push_slot::<u16>(4, *kind, 0);
            fbb.push_slot_always(6, args);
            fbb.end_table(start)
        })
        .collect();
    let named = fbb.create_vector(&named);
    let start = fbb.start_table();
    fbb.push_slot_always(4, named);
    let root = fbb.end_table(start);
    fbb.finish_minimal(root);
    fbb.finished_data().to_vec()
}

/// An `OpenAnswer` as a shell reads it: the app's constants (the name of
/// the app, of them) and the outcome.
#[derive(Debug)]
pub struct OpenAnswer {
    pub app_name: String,
    /// Each view named, as answered; a failed open's text.
    pub outcome: Result<Vec<OpenedView>, String>,
}

/// A view named at the open, as answered: its kind, its bytes and their
/// digest.
#[derive(Debug)]
pub struct OpenedView {
    pub kind: u16,
    pub bytes: Vec<u8>,
    pub digest: Digest,
}

impl OpenAnswer {
    /// The answer at the schema's slots: `OpenAnswer { constants:
    /// AppConstants { app_name, … }, outcome: OpenOutcome_Opened { views } |
    /// OpenOutcome_Failed { error, message } }`.
    pub fn read(bytes: &[u8]) -> Result<Self, FlatError> {
        let buffer = FlatBuffer::new(bytes);
        let root = buffer.root()?;
        let constants = root
            .table(4)?
            .ok_or_else(|| FlatError::missing("OpenAnswer.constants"))?;
        let app_name = constants
            .string(4)?
            .ok_or_else(|| FlatError::missing("AppConstants.app_name"))?
            .to_string();
        let outcome = root
            .union(6, 8)?
            .ok_or_else(|| FlatError::missing("OpenAnswer.outcome"))?;
        let outcome = match outcome.tag {
            1 => Ok(outcome
                .table
                .vector(4)?
                .ok_or_else(|| FlatError::missing("OpenOutcome_Opened.views"))?
                .tables()?
                .iter()
                .map(opened_view)
                .collect::<Result<_, _>>()?),
            _ => Err(outcome
                .table
                .string(8)?
                .ok_or_else(|| FlatError::missing("OpenOutcome_Failed.message"))?
                .to_string()),
        };
        Ok(Self { app_name, outcome })
    }
}

/// `OpenedView { kind, args_digest, bytes, digest }` at its slots.
fn opened_view(view: &FlatTable<'_>) -> Result<OpenedView, FlatError> {
    let bytes = view
        .bytes(8)?
        .ok_or_else(|| FlatError::missing("OpenedView.bytes"))?;
    let digest = view
        .bytes(10)?
        .ok_or_else(|| FlatError::missing("OpenedView.digest"))?;
    let half = |bytes: &[u8]| {
        bytes
            .iter()
            .fold(0u64, |half, byte| half << 8 | u64::from(*byte))
    };
    let (high, low) = digest.split_at(8);
    Ok(OpenedView {
        kind: view.scalar(4, 0u16)?,
        bytes: bytes.to_vec(),
        digest: (half(high), half(low)),
    })
}

/// How an open ended: its status, the handle of an open made, and the
/// bytes it was answered with – an `OpenAnswer`, or the reason of an open
/// not made.
pub struct Opening {
    pub status: i32,
    pub shell: Option<Shell>,
    pub bytes: Vec<u8>,
}

impl Opening {
    /// The answer of an open made or failed.
    pub fn answer(&self) -> OpenAnswer {
        OpenAnswer::read(&self.bytes).expect("an open's answer is an OpenAnswer")
    }

    /// Why the app is not open: a failed open's text, or the reason of an
    /// open not made.
    pub fn reason(&self) -> String {
        match self.status {
            status::FAILED => self
                .answer()
                .outcome
                .expect_err("a failed open's answer is the failure"),
            _ => String::from_utf8(self.bytes.clone()).expect("a reason is UTF-8"),
        }
    }
}

/// A runtime the test holds through its handle, given back when dropped –
/// without a write: the transport's free does not flush, so a test that
/// opens the database again calls [`Shell::background`] first.
pub struct Shell(*mut AmbossShell);

impl Drop for Shell {
    fn drop(&mut self) {
        // SAFETY: the handle `open` answered, given back once.
        unsafe { amboss_shell_free(self.0) };
    }
}

impl Shell {
    /// Opens the runtime on the database at `path`, as the app opens it,
    /// naming no views: the handle, or the reason it is not open.
    pub fn open(path: &Path) -> Result<Shell, String> {
        let mut opening = Self::opening(&open_message(path), &[]);
        opening.shell.take().ok_or_else(|| opening.reason())
    }

    /// Opens the runtime with `message`, the bytes a shell hands the open,
    /// naming the views of `views` (an `OpenViews`; none for no views).
    pub fn opening(message: &[u8], views: &[u8]) -> Opening {
        let (context, answers) = context();
        // SAFETY: `message` and `views` are read before the call returns;
        // `on_opened` takes the context on any thread.
        unsafe {
            amboss_shell_open(
                message.as_ptr(),
                message.len(),
                views.as_ptr(),
                views.len(),
                context,
                Some(on_opened),
            );
        }
        let opened = heard(&answers);
        Opening {
            status: opened.status,
            shell: (opened.shell != 0).then_some(Shell(opened.shell as *mut AmbossShell)),
            bytes: opened.bytes,
        }
    }

    /// The stale notices from now on, a view kind each.
    pub fn listen(&self) -> mpsc::Receiver<u16> {
        let (told, heard) = mpsc::channel::<u16>();
        let context = Box::into_raw(Box::new(told)).cast();
        // SAFETY: a live handle; the callbacks take the context on any
        // thread until `on_release` gives it back.
        let listened = unsafe {
            amboss_shell_listen(
                self.0,
                context,
                Some(on_stale),
                None,
                Some(on_release),
                std::ptr::null_mut(),
            )
        };
        assert_eq!(listened, status::ANSWERED);
        heard
    }

    pub fn start(&self) {
        // SAFETY: a live handle; no reason asked for.
        let started = unsafe { amboss_shell_start(self.0, std::ptr::null_mut()) };
        assert_eq!(started, status::ANSWERED);
    }

    pub fn resume(&self) {
        // SAFETY: a live handle; no reason asked for.
        let resumed = unsafe { amboss_shell_resume(self.0, std::ptr::null_mut()) };
        assert_eq!(resumed, status::ANSWERED);
    }

    /// Leaves the foreground: answered once everything pending is written.
    pub fn background(&self) -> Answer {
        let (context, answers) = context();
        // SAFETY: a live handle; `on_done` takes the context on any thread.
        unsafe { amboss_shell_background(self.0, context, Some(on_done)) };
        heard(&answers)
    }

    /// Emits `event`: answered once its command's change was made.
    pub fn emit(&self, event: &[u8]) -> Answer {
        let (context, answers) = context();
        // SAFETY: a live handle; `event` read before the call returns.
        unsafe {
            amboss_shell_emit(self.0, event.as_ptr(), event.len(), context, Some(on_done));
        }
        heard(&answers)
    }

    /// The view of `kind` for a shell holding the digest `held`.
    pub fn pull(&self, kind: u16, args: &[u8], held: Option<Digest>) -> Answer {
        let (context, answers) = context();
        let (high, low) = held.unwrap_or((0, 0));
        // SAFETY: a live handle; `args` copied before the call returns.
        unsafe {
            amboss_shell_pull(
                self.0,
                kind,
                args.as_ptr(),
                args.len(),
                held.is_some(),
                high,
                low,
                context,
                Some(on_pulled),
            );
        }
        heard(&answers)
    }

    pub fn query(&self, query: &[u8]) -> Answer {
        let (context, answers) = context();
        // SAFETY: a live handle; `query` copied before the call returns.
        unsafe { amboss_shell_query(self.0, query.as_ptr(), query.len(), context, Some(on_done)) };
        heard(&answers)
    }
}

/// A runtime on `name`'s database in the tests' temporary folder, opened
/// for the first time.
pub fn fresh_runtime(name: &str) -> Shell {
    let path = database(name);
    let _ = std::fs::remove_file(&path);
    runtime_on(&path)
}

/// `name`'s database file in the tests' temporary folder.
pub fn database(name: &str) -> PathBuf {
    Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("{name}.db"))
}

/// A runtime on the database at `path`, as the app opens it.
pub fn runtime_on(path: &Path) -> Shell {
    Shell::open(path).unwrap_or_else(|reason| panic!("the runtime starts: {reason}"))
}
