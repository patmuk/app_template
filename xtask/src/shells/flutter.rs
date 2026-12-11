//! `shell_flutter`: the `.arb` files, and the Dart typed layer over flatc's
//! readers (`flatc --dart` beside it).

use amboss_codegen::codegen::{DartFiles, write_flutter};
use amboss_i18n_catalog::{TypedFlutterImports, write_flutter_typed};

use super::Shell;

const IMPORTS: TypedFlutterImports = TypedFlutterImports {
    // The schema's Dart typed layer (`cargo xtask schema --flutter`), where
    // the phrases' `TextPhrase` is.
    layer: "package:myapp/schema/app.dart",
    // gen-l10n's output (`l10n.yaml`).
    l10n: "package:myapp/i18n_generated/l10n/app_localizations.dart",
};

/// The Flutter shell's part.
pub const SHELL: Shell = Shell {
    i18n_flag: "--flutter",
    i18n_help: "Flutter's .arb files and phrase_text.dart",
    schema_flag: "--flutter",
    schema_help: "the Dart typed layer <dir>/app.dart",
    write_texts: |catalog, source, folder| write_flutter_typed(catalog, source, folder, &IMPORTS),
    write_layer: |files, phrases| {
        write_flutter(
            files.core,
            Some(phrases),
            &DartFiles {
                fbs: files.fbs,
                dart: files.folder,
            },
        )
    },
};
