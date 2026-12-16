//! `shell_kotlin`: Android's string resources, and the Kotlin typed layer,
//! which reads the bytes itself (no flatc).

use amboss_codegen::codegen::{KotlinFiles, write_kotlin};
use amboss_i18n_catalog::{TypedAndroidPackages, write_android_typed};

use super::Shell;

/// The package of the schema's Kotlin typed layer (`schema --kotlin`).
const LAYER_PACKAGE: &str = "app.myapp.schema";
const PACKAGES: TypedAndroidPackages = TypedAndroidPackages {
    // The schema's Kotlin typed layer, where the phrases' `CorePhrase` is.
    layer: LAYER_PACKAGE,
    // The app's `R` (`namespace` in the app's `build.gradle.kts`).
    resources: "app.myapp",
};

/// The Compose shell's part.
pub const SHELL: Shell = Shell {
    i18n_flag: "--android",
    i18n_help: "Android's resources, PhraseText.kt and ShellPhrase.kt",
    schema_flag: "--kotlin",
    schema_help: "the Kotlin typed layer, its package's folders under <dir>",
    write_texts: |catalog, source, folder| write_android_typed(catalog, source, folder, &PACKAGES),
    write_layer: |files, phrases| {
        write_kotlin(
            files.core,
            Some(phrases),
            &KotlinFiles {
                fbs: files.fbs,
                kotlin: files.folder,
                package: LAYER_PACKAGE,
            },
        )
    },
};
