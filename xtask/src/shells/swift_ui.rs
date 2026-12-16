//! `shell_swift_ui`: the string catalog, and the Swift typed layer over the
//! code flatc writes from the schema (`flatc --swift` beside it, one
//! module).

use amboss_codegen::codegen::{SwiftFiles, write_swift};
use amboss_i18n_catalog::write_apple_typed;

use super::Shell;

/// The SwiftUI shell's part.
pub const SHELL: Shell = Shell {
    i18n_flag: "--apple",
    i18n_help: "Apple's string catalog, CorePhrase+Text.swift and ShellPhrase.swift",
    schema_flag: "--swift",
    schema_help: "the Swift typed layer <dir>/app.swift",
    write_texts: write_apple_typed,
    write_layer: |files, phrases| {
        write_swift(
            files.core,
            Some(phrases),
            &SwiftFiles {
                fbs: files.fbs,
                swift: files.folder,
            },
        )
    },
};
