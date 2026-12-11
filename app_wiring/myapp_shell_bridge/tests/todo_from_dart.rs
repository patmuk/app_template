//! The sample's add as the Flutter shell writes it, emitted through the
//! bridge's C ABI: its bytes are the golden fixture `todo_add.bin`, which
//! the Dart test writes (`shells/shell_flutter/test/todo_command_bytes_test.dart`).

#[path = "support/flutter_fixtures.rs"]
mod fixtures;
mod support;

use amboss_shell_ffi::status;
use app_wiring::api::domain::todo_model::TodoTitle;
use app_wiring::api::runtime_api::Events;
use app_wiring::api::shell_api::cqrs::TodoModelCommand;
use fixtures::fixture;
use support::fresh_runtime;

/// `ViewKind::TodoList`'s value.
const TODO_LIST: u16 = 0;

/// What to do when the fixture is stale: a change of the schema changes
/// the bytes Dart writes, and the Dart test writes them again.
const REWRITE: &str = "rewrite it after a change of the schema: `just flutter-gen`, then \
    `flutter test --update-goldens test/todo_command_bytes_test.dart` in shells/shell_flutter";

/// The title the Dart test added.
fn milk() -> TodoTitle {
    TodoTitle::try_new("Milk".to_string()).unwrap_or_else(|refusal| panic!("{refusal}"))
}

/// The add of "Milk" the Dart test wrote.
fn written_by_dart() -> Vec<u8> {
    let path = fixture("todo_add.bin");
    std::fs::read(&path).unwrap_or_else(|error| panic!("{}: {error} – {REWRITE}", path.display()))
}

// Scenario: the Dart test writes an add of "Milk" with the typed layer's
// writer (the fixture `todo_add.bin`): Rust reads it as that event, and
// emitted it changes the list – a pull with the digest held before hands the
// list again. A fixture the schema no longer reads so says how to rewrite
// it.
#[test]
fn an_add_written_by_dart_is_read_and_received() {
    let bytes = written_by_dart();
    let event = Events::from_flat(&bytes)
        .unwrap_or_else(|error| panic!("todo_add.bin is no event ({error:?}) – {REWRITE}"));
    assert_eq!(
        format!("{event:?}"),
        format!("{:?}", Events::from(TodoModelCommand::Add(milk()))),
        "todo_add.bin is not the add of \"Milk\" – {REWRITE}"
    );
    let runtime = fresh_runtime("dart_add");
    let before = runtime.pull(TODO_LIST, &[], None);
    assert_eq!(before.status, status::ANSWERED);

    assert_eq!(runtime.emit(&bytes).status, status::ANSWERED);

    let after = runtime.pull(TODO_LIST, &[], Some(before.digest));
    assert_eq!(after.status, status::ANSWERED);
    assert_ne!(after.digest, before.digest);
}
