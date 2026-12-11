//! The schema's Rust typed layer, written into `OUT_DIR`: what crosses,
//! read from the core crate (`app_core`) with the phrases' part of the
//! translation files (`app_wiring/i18n/locales`) merged in, as `layer.rs`,
//! and the layer's `TextPhrase` worded by the app's tables as
//! `text_phrase.rs`. No tool runs: the layer reads and writes with
//! `app_wiring::flat`.

use std::path::PathBuf;
use std::process::ExitCode;

use amboss_codegen::codegen::{RustFiles, build_rust};
use amboss_i18n_catalog::{read_locales, write_rust_typed};

/// The core crate and the translation files, relative to this crate.
const CORE: &str = "../../app_core";
const LOCALES: &str = "../../app_wiring/i18n/locales";
/// How the generated files' headers name the translation files.
const LOCALES_NAMED: &str = "app_wiring/i18n/locales";

fn main() -> ExitCode {
    match write_layer() {
        Ok(()) => ExitCode::SUCCESS,
        Err(reason) => {
            eprintln!("the Rust typed layer: {reason}");
            ExitCode::FAILURE
        }
    }
}

fn write_layer() -> Result<(), String> {
    let manifest = std::env::var_os("CARGO_MANIFEST_DIR")
        .map(PathBuf::from)
        .ok_or("CARGO_MANIFEST_DIR is not set: this runs in a build script")?;
    let out = std::env::var_os("OUT_DIR")
        .map(PathBuf::from)
        .ok_or("OUT_DIR is not set: this runs in a build script")?;
    let locales = manifest.join(LOCALES);
    println!("cargo::rerun-if-changed={}", locales.display());
    let catalog = read_locales(&locales).map_err(|error| error.to_string())?;
    let phrases = catalog
        .schema_part()
        .map_err(|error| format!("the phrases' part of the schema: {error}"))?;
    build_rust(
        &manifest.join(CORE),
        Some(phrases),
        &RustFiles {
            rust: &out.join("layer.rs"),
            flat: "app_wiring::flat",
        },
    )
    .map_err(|error| error.to_string())?;
    write_rust_typed(
        &catalog,
        LOCALES_NAMED,
        &out.join("text_phrase.rs"),
        "app_wiring::i18n",
    )
    .map_err(|error| error.to_string())
}
