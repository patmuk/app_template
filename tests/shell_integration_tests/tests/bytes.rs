//! What the core answers a shell's bytes it cannot take – read by the
//! client as the core's error, whatever the app's models –, and the app's
//! constants its open is answered with.

use rust_shell_client::CoreError;
use rust_shell_client::layer::ProcessingError;
use shell_integration_tests::TestApp;

/// Bytes that are no message of the schema.
const NOT_A_MESSAGE: &[u8] = &[0xff, 0x00, 0x13];

// Scenario: the app opens: its open is answered with the app's constants,
// the same for every shell.
#[test]
fn the_open_is_answered_with_the_apps_constants() {
    let app = TestApp::started().unwrap();

    assert_eq!(app.constants.app_name, "MyApp");
    assert!(app.constants.screen_spacing > 0);
}

// Scenario: bytes that are no event are answered with the core's error
// at once; no command is called, no view is stale.
#[test]
fn bytes_that_are_no_event_are_answered_with_the_error() {
    let app = TestApp::started().unwrap();
    app.take_stale();

    let answer = app.process(NOT_A_MESSAGE);

    assert!(
        matches!(
            answer,
            Err(CoreError::Failed {
                error: ProcessingError::Malformed { .. },
                ..
            })
        ),
        "{answer:?}"
    );
    assert!(app.take_stale().is_empty());
}

// Scenario: a query of bytes that are no query, and a pull of a view the
// app does not have, are answered with the core's error.
#[test]
fn a_query_and_a_pull_the_core_cannot_take_are_answered_with_the_error() {
    let app = TestApp::started().unwrap();

    let asked = app.client.query(NOT_A_MESSAGE, |bytes| Ok(bytes.to_vec()));
    let pulled = app.client.view(u16::MAX, &[], |bytes| Ok(bytes.to_vec()));

    for answer in [asked, pulled] {
        assert!(
            matches!(
                answer,
                Err(CoreError::Failed {
                    error: ProcessingError::Malformed { .. },
                    ..
                })
            ),
            "{answer:?}"
        );
    }
}
