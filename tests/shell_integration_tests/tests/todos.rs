//! The sample app's scenarios: the todos through the runtime, as a shell
//! emits and reads them – as bytes, written and read by the schema's typed
//! layer.

use pretty_assertions::assert_eq;
use shell_integration_tests::{START_MS, TestApp};

use app_wiring::runtime::PERSISTENCE_PACE;

use app_wiring::api::runtime_api::call_shell_fn;
use rust_shell_client::layer::shell_fns::ShellFns;
use rust_shell_client::layer::{
    ProcessingError, TextPhrase, TitleRefusal, TodoId, TodoList, TodoModelProcessingError,
    TodoState, TodoTitle, ViewKind, todo_model_event,
};
use rust_shell_client::{CoreError, shell_call};

fn list(app: &TestApp) -> TodoList {
    app.client
        .view(ViewKind::TodoList.value(), &[], TodoList::from_bytes)
        .unwrap()
}

/// The list as (id, title, state, created) rows.
fn rows(app: &TestApp) -> Vec<(u64, String, TodoState, i64)> {
    list(app)
        .todos
        .into_iter()
        .map(|row| (row.id.0, row.title, row.state, row.created_ms))
        .collect()
}

fn add(app: &TestApp, title: &str) -> Result<(), CoreError> {
    app.process(&todo_model_event::add(TodoTitle(title.to_string())))
}

/// The title of `command` the core refused as it read the command's bytes,
/// with the title rule's text of the refusal.
fn refused_title(command: &str, reason: &str) -> ProcessingError {
    ProcessingError::RefusedArgument {
        field: format!("TodoModel::{command}.title (TodoTitle)"),
        reason: reason.to_string(),
    }
}

// Scenario: an added todo is listed, open, with the instant it was
// created; the shell is told the list is stale.
#[test]
fn an_added_todo_is_listed_open_with_its_creation() {
    let app = TestApp::started().unwrap();
    app.take_stale();
    add(&app, "buy milk").unwrap();
    app.advance_clock(60_000);
    add(&app, "call Ada").unwrap();
    assert_eq!(
        rows(&app),
        [
            (1, "buy milk".to_string(), TodoState::Open, START_MS),
            (
                2,
                "call Ada".to_string(),
                TodoState::Open,
                START_MS + 60_000
            ),
        ]
    );
    assert_eq!(list(&app).open_count, 2);
    assert_eq!(app.take_stale(), [ViewKind::TodoList.value(); 2]);
}

// Scenario: a blank or a 201-character title crosses as the event's
// bytes and is refused as the core reads them (`TodoTitle`'s validating
// function): the argument named with the rule's text, and the phrase to
// show with its values; no command is called, nothing added or stale.
#[test]
fn a_refused_title_adds_nothing() {
    let app = TestApp::started().unwrap();
    app.take_stale();
    for (title, reason, phrase) in [
        ("   ", "the title is empty", TextPhrase::TitleEmpty),
        (
            &"x".repeat(201)[..],
            "the title has more than 200 characters",
            TextPhrase::TitleTooLong { max: 200 },
        ),
    ] {
        assert_eq!(
            add(&app, title),
            Err(CoreError::Refused {
                error: refused_title("add", reason),
                phrase,
            })
        );
    }
    assert!(rows(&app).is_empty());
    assert!(app.take_stale().is_empty());
}

// Scenario: a shell asks the title rule while the user types (the shell
// function): a draft meets the refusal an add of it meets, and a draft
// it lets through is added.
#[test]
fn a_draft_is_refused_as_its_add_would_be() {
    let app = TestApp::started().unwrap();
    let fns = ShellFns(|kind, args: &[u8]| shell_call(call_shell_fn(kind, args)));
    for (draft, refusal, reason) in [
        ("   ", TitleRefusal::Empty, "the title is empty"),
        (
            &"x".repeat(201)[..],
            TitleRefusal::TooLong { max: 200 },
            "the title has more than 200 characters",
        ),
    ] {
        assert_eq!(
            fns.title_refusal(draft.to_string()),
            Ok(Some(refusal.clone()))
        );
        assert!(matches!(
            add(&app, draft),
            Err(CoreError::Refused { error, .. }) if error == refused_title("add", reason)
        ));
    }

    assert_eq!(fns.title_refusal(" buy milk ".to_string()), Ok(None));
    add(&app, " buy milk ").unwrap();
    assert_eq!(list(&app).todos[0].title, "buy milk");
}

// Scenario: the app is saved as it leaves the foreground, killed and
// started again: the same todos, ids and instants.
#[test]
fn the_todos_survive_a_restart() {
    let app = TestApp::started().unwrap();
    add(&app, "buy milk").unwrap();
    add(&app, "call Ada").unwrap();
    let before = rows(&app);
    app.background().unwrap();

    let app = app.restarted().unwrap();
    assert_eq!(rows(&app), before);
}

// Scenario: the app stays in the foreground past the saving's pace, is
// killed and started again: the todos were written without a background.
#[test]
fn the_todos_are_saved_at_the_pace_without_a_background() {
    let app = TestApp::started().unwrap();
    add(&app, "buy milk").unwrap();
    let before = rows(&app);
    let latest_ms = i64::try_from(PERSISTENCE_PACE.latest.as_millis()).unwrap();
    app.wait(latest_ms);

    let app = app.restarted().unwrap();
    assert_eq!(rows(&app), before);
}

fn id(raw: u64) -> TodoId {
    TodoId(raw)
}

// Scenario: toggled done, a todo leaves the open count; toggled again it
// is open; a rename replaces its title; a delete removes it; clearing
// removes the done ones and keeps the open.
#[test]
fn the_list_follows_toggle_rename_delete_and_clear() {
    let app = TestApp::started().unwrap();
    for title in ["a", "b", "c", "d"] {
        add(&app, title).unwrap();
    }
    app.process(&todo_model_event::toggle_done(id(2))).unwrap();
    app.process(&todo_model_event::toggle_done(id(3))).unwrap();
    app.process(&todo_model_event::toggle_done(id(3))).unwrap();
    assert_eq!(list(&app).open_count, 3);
    app.process(&todo_model_event::rename(
        id(1),
        TodoTitle("a, renamed".to_string()),
    ))
    .unwrap();
    app.process(&todo_model_event::delete(id(4))).unwrap();
    let titles_and_states = |app: &TestApp| -> Vec<(u64, String, TodoState)> {
        rows(app)
            .into_iter()
            .map(|(id, title, state, _)| (id, title, state))
            .collect()
    };
    assert_eq!(
        titles_and_states(&app),
        [
            (1, "a, renamed".into(), TodoState::Open),
            (2, "b".into(), TodoState::Done),
            (3, "c".into(), TodoState::Open),
        ]
    );
    app.process(&todo_model_event::clear_done()).unwrap();
    assert_eq!(
        titles_and_states(&app),
        [
            (1, "a, renamed".into(), TodoState::Open),
            (3, "c".into(), TodoState::Open),
        ]
    );
}

// Scenario: a toggle then a delete of one todo, stamped together and
// their changes made by hand, the delete's begun first: the toggle lands,
// then the delete – the delete waits its turn, so the toggle finds its
// todo.
#[test]
fn taps_on_one_todo_land_in_the_order_stamped() {
    let app = TestApp::started().unwrap();
    add(&app, "a").unwrap();

    let [toggled, deleted] = app.process_stamped_together(
        &todo_model_event::toggle_done(id(1)),
        &todo_model_event::delete(id(1)),
    );
    toggled.unwrap();
    deleted.unwrap();
    assert_eq!(rows(&app), []);
}

// Scenario: eight todos, each toggled and then deleted – sixteen taps
// emitted at once as a device emits them, each numbered as it is emitted
// and its command called on a thread of the runtime's: every delete waits
// for its todo's toggle, so every toggle finds its todo, every tap is
// answered Ok and the list ends empty.
#[test]
fn taps_emitted_at_once_land_in_their_order_on_the_apps_threads() {
    let app = TestApp::started().unwrap();
    for title in ["a", "b", "c", "d", "e", "f", "g", "h"] {
        add(&app, title).unwrap();
    }
    let taps: Vec<Vec<u8>> = (1..=8)
        .flat_map(|raw| {
            [
                todo_model_event::toggle_done(id(raw)),
                todo_model_event::delete(id(raw)),
            ]
        })
        .collect();

    let answers = app.process_emitted_at_once(&taps);

    assert_eq!(answers, vec![Ok(()); 16]);
    assert_eq!(rows(&app), []);
}

// Scenario: a rename to an empty title is refused as an add is; the
// title stays.
#[test]
fn a_refused_rename_keeps_the_title() {
    let app = TestApp::started().unwrap();
    add(&app, "a").unwrap();

    assert_eq!(
        app.process(&todo_model_event::rename(
            id(1),
            TodoTitle("  ".to_string())
        )),
        Err(CoreError::Refused {
            error: refused_title("rename", "the title is empty"),
            phrase: TextPhrase::TitleEmpty,
        })
    );
    assert_eq!(list(&app).todos[0].title, "a");
}

// Scenario: a todo the list no longer holds is refused by name, with the
// core's text of it.
#[test]
fn an_unknown_todo_is_refused() {
    let app = TestApp::started().unwrap();
    assert_eq!(
        app.process(&todo_model_event::delete(id(7))),
        Err(CoreError::Failed {
            error: ProcessingError::TodoModelProcessingError(
                TodoModelProcessingError::UnknownTodo { id: TodoId(7) }
            ),
            message: "Error during processing: there is no todo TodoId(7)".to_string(),
        })
    );
}
