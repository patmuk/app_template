//! The bytes Rust writes that the Dart tests read
//! (`shells/shell_flutter/test/fixtures/`). They hold the schema: the
//! sample's removal writes them afresh (`xtask/remove_sample.sh`).

#[path = "support/flutter_fixtures.rs"]
mod fixtures;
mod support;

use amboss_shell_ffi::status;
use app_wiring::i18n::{Phrase, to_flat};
use fixtures::assert_written_as_fixture;
use support::fresh_runtime;

/// Three bytes that are no event.
const NO_EVENT: &[u8] = &[1, 2, 3];

// Scenario: the error bytes that are no event are answered with are the
// fixture the Dart test reads a `ProcessingError` from.
#[test]
fn the_error_of_no_event_is_the_fixture_dart_reads() {
    let runtime = fresh_runtime("no_event_fixture");

    let answer = runtime.emit(NO_EVENT);

    assert_eq!(answer.status, status::FAILED);
    assert_written_as_fixture("error_malformed.bin", &answer.bytes);
}

// Scenario: the phrase `start-failed` with its reason, as Rust writes it
// for a shell that speaks bytes: the fixture the Dart test reads and words.
#[test]
fn a_phrase_is_written_as_the_fixture_dart_reads() {
    let phrase = Phrase::StartFailed {
        reason: "the disk is full".to_string(),
    };

    assert_written_as_fixture("phrase_start_failed.bin", &to_flat(&phrase));
}
