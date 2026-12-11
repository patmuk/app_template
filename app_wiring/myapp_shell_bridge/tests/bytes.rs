//! The bridge's C ABI on the real core over a database file: the open's
//! answer, what a shell emits, pulls and asks crosses as bytes, its
//! refusals as the error's bytes; a shell function's call, its answer in
//! the shell's buffer or handed.

mod support;

use amboss_shell_ffi::c_abi::HandedBytes;
use amboss_shell_ffi::{amboss_shell_bytes_free, status};
use myapp_shell_bridge::amboss_shell_call;
use support::{Shell, fresh_runtime, open_message, open_views};

/// A kind no view of the app has: views are numbered from 0, far fewer.
const NO_VIEW: u16 = u16::MAX;

/// Three bytes that are no event.
const NO_EVENT: &[u8] = &[1, 2, 3];

/// A kind no shell function of the app has: they are numbered from 0, far
/// fewer.
const NO_SHELL_FN: u16 = u16::MAX;

/// A shell function's call through the C ABI, as a shell makes it – no
/// runtime –, its answer copied into `buffer` where it fits, else handed
/// and given back: the status, the answer's bytes, and whether they were
/// handed.
fn call(kind: u16, args: &[u8], buffer: Option<&mut [u8]>) -> (i32, Vec<u8>, bool) {
    let (at, capacity) = buffer.map_or((std::ptr::null_mut(), 0), |buffer| {
        (buffer.as_mut_ptr(), buffer.len())
    });
    let mut out = HandedBytes {
        ptr: std::ptr::null(),
        len: 0,
        token: std::ptr::null_mut(),
    };
    // SAFETY: `args` and the buffer live through the call, neither overlaps
    // `out`.
    let status =
        unsafe { amboss_shell_call(kind, args.as_ptr(), args.len(), at, capacity, &mut out) };
    let handed = !out.token.is_null();
    // SAFETY: the answer's `len` bytes at `ptr`, in the buffer or handed
    // until the token is given back below.
    let bytes = unsafe { std::slice::from_raw_parts(out.ptr, out.len) }.to_vec();
    // SAFETY: the token of this call's answer, given back once (a null one
    // frees nothing).
    unsafe { amboss_shell_bytes_free(out.token) };
    (status, bytes, handed)
}

// Scenario: the shell emits three bytes that are no event: the answer is
// "failed" with the error's bytes (the reader's `Malformed`), no command is
// called.
#[test]
fn an_emit_of_bytes_that_are_no_event_is_answered_with_the_errors_bytes() {
    let runtime = fresh_runtime("no_event");

    let answer = runtime.emit(NO_EVENT);

    assert_eq!(answer.status, status::FAILED);
    assert!(!answer.bytes.is_empty());
}

// Scenario: a shell calls a kind no shell function has, as every app's
// dispatcher answers it: "failed" with the error's bytes, which name the
// kind, copied into the shell's buffer.
#[test]
fn a_call_of_no_shell_function_is_answered_with_the_errors_bytes() {
    let mut buffer = [0u8; 256];

    let (status, bytes, handed) = call(NO_SHELL_FN, &[], Some(&mut buffer));

    assert_eq!(status, status::FAILED);
    assert!(!handed, "an error this small fits the buffer");
    let named = format!("no shell function is of the kind {NO_SHELL_FN}");
    assert!(
        bytes.windows(named.len()).any(|at| at == named.as_bytes()),
        "{bytes:?}"
    );
}

// Scenario: a shell function's answer longer than the shell's buffer is
// handed with a token – the same bytes – and given back; so is one called
// without a buffer.
#[test]
fn an_answer_longer_than_the_buffer_is_handed() {
    let mut buffer = [0u8; 256];
    let (_, in_buffer, _) = call(NO_SHELL_FN, &[], Some(&mut buffer));

    let (status, bytes, handed) = call(NO_SHELL_FN, &[], Some(&mut [0u8; 4]));
    let (unbuffered, without, handed_without) = call(NO_SHELL_FN, &[], None);

    assert_eq!(status, status::FAILED);
    assert!(handed, "longer than 4 bytes: handed");
    assert_eq!(bytes, in_buffer);
    assert_eq!(unbuffered, status::FAILED);
    assert!(handed_without, "no buffer: handed");
    assert_eq!(without, in_buffer);
}

// Scenario: the shell pulls a kind no view has, and asks bytes that are no
// query: each is refused, "failed" with the error's bytes.
#[test]
fn a_pull_of_no_view_and_a_query_of_no_query_are_refused() {
    let runtime = fresh_runtime("no_view");

    let pull = runtime.pull(NO_VIEW, &[], None);
    let query = runtime.query(&[9]);

    assert_eq!(pull.status, status::FAILED);
    assert!(!pull.bytes.is_empty());
    assert_eq!(query.status, status::FAILED);
    assert!(!query.bytes.is_empty());
}

// Scenario: the app starts, goes to the background and comes back; each
// flush is answered once written, and the database it saved to opens
// again.
#[test]
fn the_lifecycle_runs_and_the_saved_database_opens_again() {
    let path = support::database("lifecycle");
    let _ = std::fs::remove_file(&path);
    let runtime = support::runtime_on(&path);

    runtime.start();
    assert_eq!(runtime.background().status, status::ANSWERED);
    runtime.resume();
    assert_eq!(runtime.background().status, status::ANSWERED);
    drop(runtime);

    support::runtime_on(&path);
}

// Scenario: the shell opens naming no views: the answer is "answered",
// with the app's constants and no views.
#[test]
fn an_open_is_answered_with_the_apps_constants() {
    let path = support::database("constants");
    let _ = std::fs::remove_file(&path);

    let opening = Shell::opening(&open_message(&path), &open_views(&[]));

    assert_eq!(opening.status, status::ANSWERED);
    assert!(opening.shell.is_some());
    let answer = opening.answer();
    assert_eq!(answer.app_name, "MyApp");
    assert_eq!(answer.outcome.map(|views| views.len()), Ok(0));
}

// Scenario: a database whose folder is a file does not open: the open
// "failed", answered with the app's constants and the error's text, which
// says why; no runtime is made.
#[test]
fn a_database_that_cannot_be_opened_is_why_the_core_did_not_start() {
    let file = support::database("not_a_folder");
    std::fs::write(&file, b"a file").expect("the file is written");

    let opening = Shell::opening(&open_message(&file.join("app.db")), &[]);

    assert_eq!(opening.status, status::FAILED);
    assert!(opening.shell.is_none());
    let answer = opening.answer();
    assert_eq!(answer.app_name, "MyApp");
    assert!(answer.outcome.is_err_and(|reason| !reason.is_empty()));
}

// Scenario: the shell opens with three bytes that are no open message: the
// open "failed", answered with the app's constants and the error's text;
// no database is opened.
#[test]
fn an_open_message_the_core_cannot_read_is_why_the_core_did_not_start() {
    let opening = Shell::opening(&[1, 2, 3], &[]);

    assert_eq!(opening.status, status::FAILED);
    assert!(opening.shell.is_none());
    let answer = opening.answer();
    assert_eq!(answer.app_name, "MyApp");
    assert!(answer.outcome.is_err_and(|reason| !reason.is_empty()));
}

// Scenario: the shell names a view no kind of the app has at its open: the
// view cannot be pulled, so the open "failed", with the constants and the
// error's text.
#[test]
fn a_view_named_at_the_open_that_cannot_be_pulled_fails_the_open() {
    let path = support::database("no_view_named");
    let _ = std::fs::remove_file(&path);

    let opening = Shell::opening(&open_message(&path), &open_views(&[(NO_VIEW, &[])]));

    assert_eq!(opening.status, status::FAILED);
    assert!(opening.shell.is_none());
    assert!(opening.answer().outcome.is_err());
}
