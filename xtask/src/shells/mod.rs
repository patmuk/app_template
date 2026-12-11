//! The shells: what `cargo xtask` writes for each, a file per shell.

use std::path::{Path, PathBuf};

use amboss_codegen::codegen::{CodegenError, Schema};
use amboss_i18n_catalog::{Catalog, FileError};

mod flutter; // shell:flutter
mod kotlin; // shell:kotlin
mod swift_ui; // shell:swift_ui

/// One shell's part of `cargo xtask i18n` and `schema`.
pub struct Shell {
    /// The flag of `i18n` that writes its texts.
    pub i18n_flag: &'static str,
    /// What `i18n` writes for it.
    pub i18n_help: &'static str,
    /// The flag of `schema` that writes its typed layer.
    pub schema_flag: &'static str,
    /// What `schema` writes for it, beside the schema.
    pub schema_help: &'static str,
    /// The catalog's texts, read from the locales' folder, into a folder.
    pub write_texts: fn(&Catalog, &str, &Path) -> Result<(), FileError>,
    /// The typed layer of the core crate's schema with the phrases' part,
    /// and the schema's `.fbs`; the layer's path.
    pub write_layer: fn(&LayerFiles<'_>, Schema) -> Result<PathBuf, CodegenError>,
}

/// Where a typed layer is read from and written to.
pub struct LayerFiles<'a> {
    /// The app's core crate.
    pub core: &'a Path,
    /// The schema's `.fbs`, written beside the layer.
    pub fbs: &'a Path,
    /// The folder the layer is written into.
    pub folder: &'a Path,
}

/// The app's shells that have a typed layer of their own.
pub const SHELLS: &[Shell] = &[
    swift_ui::SHELL, // shell:swift_ui
    kotlin::SHELL,   // shell:kotlin
    flutter::SHELL,  // shell:flutter
];
