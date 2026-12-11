//! The sample's commands through the bridge's C ABI as bytes: the list
//! named at the open, an add the core refuses, the list's pulls and their
//! digests, the list's stale notice, a save that holds; the title rule's
//! shell function called as a shell calls it.

mod support;

use std::time::Duration;

use amboss_shell_ffi::c_abi::HandedBytes;
use amboss_shell_ffi::{amboss_shell_bytes_free, status};
use app_wiring::api::runtime_api::ShellFnKind;
use app_wiring::flat::FlatBuffer;
use app_wiring::i18n::{Phrase, to_flat};
use flatbuffers::{FlatBufferBuilder, UnionWIPOffset, WIPOffset};
use myapp_shell_bridge::amboss_shell_call;
use support::{Answer, Shell, fresh_runtime, open_message, open_views};

/// `ViewKind::TodoList`'s value.
const TODO_LIST: u16 = 0;
/// The tag of `Event_TodoModel` in the union `Event`.
const TODO_MODEL: u8 = 1;
/// The tag of `TodoModelCommand_Add` in the union `TodoModelCommand`.
const ADD: u8 = 1;
/// The title rule's kind: its place among the app's shell functions.
const TITLE_REFUSAL: u16 = ShellFnKind::TitleRefusal as u16;
/// The tag of `TitleRefusal_Empty` in the union `TitleRefusal`.
const EMPTY: u8 = 1;

/// A table whose only field is a union: its tag at the first slot, its
/// table at the second.
fn holding_union(
    fbb: &mut FlatBufferBuilder<'_>,
    tag: u8,
    value: WIPOffset<UnionWIPOffset>,
) -> WIPOffset<UnionWIPOffset> {
    let start = fbb.start_table();
    fbb.push_slot::<u8>(4, tag, 0);
    fbb.push_slot_always(6, value);
    fbb.end_table(start).as_union_value()
}

/// `EventMessage { Event_TodoModel { TodoModelCommand_Add { title } } }`,
/// written at the schema's slots.
fn add(title: &str) -> Vec<u8> {
    let mut fbb = FlatBufferBuilder::new();
    let title = fbb.create_string(title);
    let start = fbb.start_table();
    fbb.push_slot_always(4, title);
    let add = fbb.end_table(start).as_union_value();
    let model = holding_union(&mut fbb, ADD, add);
    let start = fbb.start_table();
    fbb.push_slot::<u8>(4, TODO_MODEL, 0);
    fbb.push_slot_always(6, model);
    let root = fbb.end_table(start);
    fbb.finish_minimal(root);
    fbb.finished_data().to_vec()
}

/// The list for a viewer holding `held`: its bytes and digest, or
/// "unchanged".
fn pull_list(runtime: &Shell, held: Option<&Answer>) -> Answer {
    let answer = runtime.pull(TODO_LIST, &[], held.map(|view| view.digest));
    assert!(
        [status::ANSWERED, status::UNCHANGED].contains(&answer.status),
        "the list is pulled: {answer:?}"
    );
    answer
}

// Scenario: the shell names the list at its open: the answer holds it –
// its kind, its bytes and their digest –, and a pull with that digest
// hands nothing, as the list did not change.
#[test]
fn the_list_named_at_the_open_is_answered_with_its_digest() {
    let path = support::database("open_list");
    let _ = std::fs::remove_file(&path);

    let opening = Shell::opening(&open_message(&path), &open_views(&[(TODO_LIST, &[])]));

    assert_eq!(opening.status, status::ANSWERED);
    let views = opening.answer().outcome.expect("the open is answered");
    let [list] = views.as_slice() else {
        panic!("one view named, one answered: {views:?}");
    };
    assert_eq!(list.kind, TODO_LIST);
    assert!(!list.bytes.is_empty());
    let runtime = opening.shell.expect("the open made the runtime");
    let pulled = runtime.pull(TODO_LIST, &[], Some(list.digest));
    assert_eq!(pulled.status, status::UNCHANGED);
}

/// `ShellFnArgs_TitleRefusal { draft }`, written at the schema's slots.
fn title_refusal_args(draft: &str) -> Vec<u8> {
    let mut fbb = FlatBufferBuilder::new();
    let draft = fbb.create_string(draft);
    let start = fbb.start_table();
    fbb.push_slot_always(4, draft);
    let root = fbb.end_table(start);
    fbb.finish_minimal(root);
    fbb.finished_data().to_vec()
}

/// The title rule's shell function called through the C ABI on `draft`,
/// as a shell calls it within a frame – no runtime, its answer in the
/// shell's buffer: the status and the tag of the refusal
/// (`ShellFnResult_TitleRefusal { value }`; 0 for none).
fn call_title_refusal(draft: &str) -> (i32, u8) {
    let args = title_refusal_args(draft);
    let mut buffer = [0u8; 256];
    let mut out = HandedBytes {
        ptr: std::ptr::null(),
        len: 0,
        token: std::ptr::null_mut(),
    };
    // SAFETY: `args` and `buffer` live through the call, neither overlaps
    // `out`; the answer is read below, before `buffer` is used again.
    let status = unsafe {
        amboss_shell_call(
            TITLE_REFUSAL,
            args.as_ptr(),
            args.len(),
            buffer.as_mut_ptr(),
            buffer.len(),
            &mut out,
        )
    };
    assert!(out.token.is_null(), "a result this small fits the buffer");
    // SAFETY: the answer's `len` bytes at `ptr`, the test's until the next
    // call with `buffer`.
    let bytes = unsafe { std::slice::from_raw_parts(out.ptr, out.len) }.to_vec();
    // SAFETY: a null token frees nothing.
    unsafe { amboss_shell_bytes_free(out.token) };
    let tag = FlatBuffer::new(&bytes)
        .root()
        .and_then(|result| result.scalar(4, 0u8))
        .expect("the result is a ShellFnResult_TitleRefusal");
    (status, tag)
}

// Scenario: a shell asks the title rule while the user types, without an
// open runtime: a blank draft meets the refusal "empty", a draft that
// would be taken none.
#[test]
fn the_title_rule_is_called_as_a_shell_calls_it() {
    assert_eq!(call_title_refusal("   "), (status::ANSWERED, EMPTY));
    assert_eq!(call_title_refusal(" buy milk "), (status::ANSWERED, 0));
}

// Scenario: an add of a blank title is refused: the answer is "refused"
// with the phrase `title-empty` as bytes, which the shell shows where the
// user typed.
#[test]
fn a_refused_add_answers_with_its_phrase() {
    let runtime = fresh_runtime("refused_add");

    let answer = runtime.emit(&add("   "));

    assert_eq!(answer.status, status::REFUSED);
    assert_eq!(answer.bytes, to_flat(&Phrase::TitleEmpty));
}

// Scenario: the list pulled hands its bytes and digest; pulled again with
// it, nothing is handed until an add changes the list.
#[test]
fn a_pull_with_the_digest_held_hands_nothing_until_a_change() {
    let runtime = fresh_runtime("held_digest");
    let first = pull_list(&runtime, None);
    assert_eq!(first.status, status::ANSWERED);
    assert!(!first.bytes.is_empty());

    assert_eq!(pull_list(&runtime, Some(&first)).status, status::UNCHANGED);
    assert_eq!(runtime.emit(&add("buy milk")).status, status::ANSWERED);

    let changed = pull_list(&runtime, Some(&first));
    assert_eq!(changed.status, status::ANSWERED);
    assert_ne!(changed.digest, first.digest);
    assert_eq!(
        pull_list(&runtime, Some(&changed)).status,
        status::UNCHANGED
    );
}

// Scenario: the shell listens, then an add changes the list: the listener
// hears the list's kind among the stale views.
#[test]
fn an_add_tells_the_listener_the_list_is_stale() {
    let runtime = fresh_runtime("stale_list");
    let stale = runtime.listen();

    assert_eq!(runtime.emit(&add("buy milk")).status, status::ANSWERED);

    let heard = std::iter::from_fn(|| stale.recv_timeout(Duration::from_secs(10)).ok())
        .find(|kind| *kind == TODO_LIST);
    assert_eq!(heard, Some(TODO_LIST));
}

// Scenario: an add, then the app goes to the background, which saves now:
// the app opened again on the same database shows the same list – its pull
// with the digest held from before hands nothing.
#[test]
fn background_saves_now_and_the_list_is_there_after_a_restart() {
    let path = support::database("restart");
    let _ = std::fs::remove_file(&path);
    let runtime = support::runtime_on(&path);
    runtime.start();
    assert_eq!(runtime.emit(&add("buy milk")).status, status::ANSWERED);
    let shown = pull_list(&runtime, None);

    assert_eq!(runtime.background().status, status::ANSWERED);
    drop(runtime);
    let again = support::runtime_on(&path);

    assert_eq!(pull_list(&again, Some(&shown)).status, status::UNCHANGED);
}
