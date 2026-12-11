//! The fixtures the Flutter shell's tests read and write.

#![allow(dead_code, reason = "each test file uses a part of what is shared")]

use std::path::{Path, PathBuf};

/// The Flutter shell's fixture `name`: bytes one side writes and the other
/// reads (`shells/shell_flutter/test/fixtures/`).
pub fn fixture(name: &str) -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../shells/shell_flutter/test/fixtures")
        .join(name)
}

/// The bytes Rust writes are the fixture `name` the Dart tests read;
/// `UPDATE_FIXTURES=1` writes them there first.
pub fn assert_written_as_fixture(name: &str, bytes: &[u8]) {
    let path = fixture(name);
    if std::env::var_os("UPDATE_FIXTURES").is_some() {
        std::fs::write(&path, bytes).expect("the fixture is written");
    }
    let fixture = std::fs::read(&path).unwrap_or_else(|error| {
        panic!(
            "{}: {error} – write it with UPDATE_FIXTURES=1",
            path.display()
        )
    });
    assert_eq!(
        bytes,
        fixture.as_slice(),
        "{name} is not what Rust writes – rewrite it with UPDATE_FIXTURES=1"
    );
}
