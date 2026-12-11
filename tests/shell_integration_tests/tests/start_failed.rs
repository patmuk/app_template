//! A start that failed on the device's store, as a shell meets it: the
//! app opened on SQLite in a file, as the bridge opens it, and why it did
//! not open read as every start-failed screen reads it (`StartFailed`).

use std::path::{Path, PathBuf};

use amboss_capabilities::clock::SystemClock;
use amboss_capabilities::persistence::{SqlitePersistence, set_aside_state};
use app_wiring::api::shell_api::capabilities::AppCapabilitiesImpl;
use app_wiring::runtime::{LoadedRuntime, ShellRuntime, StaleViews, store_failed};
use rust_shell_client::layer::{OpenFailure, StartAction};
use rust_shell_client::{Client, StartFailed};

type Device = AppCapabilitiesImpl<SqlitePersistence, SystemClock>;

/// 2026-11-28, 10:35:29 UTC: when the state was set aside.
const AT_MS: i64 = 1_795_862_129_000;

/// A folder of the test's own, empty, in the system's temporary folder.
fn temp_folder(name: &str) -> PathBuf {
    let folder =
        std::env::temp_dir().join(format!("myapp_start_failed_{}_{name}", std::process::id()));
    let _ = std::fs::remove_dir_all(&folder);
    std::fs::create_dir_all(&folder).expect("a temporary folder");
    folder
}

/// The app opened on the state at `db`, as the device opens it – or why
/// not, as the start-failed screen tells it. An error no domain code
/// handled – a write that failed – fails the scenario.
fn opened_at(db: &Path) -> Result<Client<Device>, StartFailed> {
    let loaded = SqlitePersistence::new(db)
        .map_err(|error| store_failed(&error))
        .and_then(|persistence| LoadedRuntime::new(Device::new(persistence, SystemClock)));
    match loaded {
        Ok(loaded) => {
            let listener = StaleViews::default()
                .with_unhandled_told_to(|message| panic!("unhandled: {message}"));
            let (client, _constants) = Client::open(
                ShellRuntime::without_job_thread(loaded),
                listener,
                Vec::new(),
            )
            .expect("an app that loaded answers its open");
            Ok(client)
        }
        Err(failed) => Err(StartFailed::of_open(failed).expect("an answer this build reads")),
    }
}

// Scenario: the app's state lies in a file of other bytes – damaged –: the
// open fails as unreadable, the screen tells the user to start fresh and
// offers that, not "Try again", the core's text beside it. Set aside, the
// old file lies whole under its set-aside name; the next open at the path
// starts on an empty state and opens, and opens again after that.
#[test]
fn a_state_set_aside_lets_the_next_open_start_empty() {
    let folder = temp_folder("aside");
    let db = folder.join("myapp.db");
    let damaged = [0xab_u8; 4096];
    std::fs::write(&db, damaged).expect("a damaged state");

    let failed = opened_at(&db).err().expect("the state does not load");
    assert_eq!(failed.reason, Some(OpenFailure::Unreadable));
    assert!(!failed.may_open_again);
    assert_eq!(
        failed.help().expect("the rule answers").actions,
        [StartAction::StartFresh]
    );
    assert!(
        failed.message.contains("file is not a database"),
        "{}",
        failed.message
    );

    let set_aside = set_aside_state(&db, AT_MS).expect("the state set aside");
    assert_eq!(
        std::fs::read(&set_aside.path).expect("the set-aside state"),
        damaged
    );
    assert!(!db.exists(), "nothing at the path");

    let client = opened_at(&db).expect("an empty state opens");
    client.background();
    drop(client);
    assert!(db.exists(), "the new state at the path");
    opened_at(&db).expect("the new state opens again");
    let _ = std::fs::remove_dir_all(folder);
}

// Scenario: the app's folder is a file – the state cannot be reached –: the
// open fails as no access, the screen tells the user to restart or check
// the permissions and offers "Try again", never "Start fresh".
#[test]
fn a_state_out_of_reach_offers_to_try_again() {
    let folder = temp_folder("reach");
    let not_a_folder = folder.join("a_file");
    std::fs::write(&not_a_folder, b"a file").expect("a file");

    let failed = opened_at(&not_a_folder.join("myapp.db"))
        .err()
        .expect("the state cannot be reached");
    assert_eq!(failed.reason, Some(OpenFailure::NoAccess), "{failed:?}");
    assert!(failed.may_open_again);
    assert_eq!(
        failed.help().expect("the rule answers").actions,
        [StartAction::TryAgain]
    );
    let _ = std::fs::remove_dir_all(folder);
}
