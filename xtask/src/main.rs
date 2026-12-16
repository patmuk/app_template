//! `cargo xtask <command>` — the repository's tools.
//!
//! - `i18n <flag> <dir>`: the translations (`app_wiring/i18n/locales`) as
//!   the platform's own files, and the code that words the schema's
//!   `CorePhrase` with them and holds the shells' texts (`ShellPhrase`),
//!   beside the shell's typed layer.
//! - `schema <flag> <dir>`: what crosses to the shells, which all speak
//!   bytes – the app's FlatBuffers schema, the phrases' part merged in, as
//!   `target/schema/app.fbs`, and the shell's typed layer.
//!   The flags, one per shell: [`shells`].
//! - `draft-migration`: compares the declared schema (the models'
//!   `SQL_SCHEMA`, `app_wiring::api::declared_schema()`) to the one the
//!   migrations build. Additive drift is drafted as the next numbered
//!   migration (`CREATE TABLE`, `ALTER TABLE ADD COLUMN`, `CREATE INDEX`);
//!   anything else is refused with what to hand-write.
//! - `render-icon [previewDir]`: the app icon, its web exports and the
//!   launch screens' assets, from the design sources in `assets/icon/`.

use std::path::{Path, PathBuf};
use std::process::ExitCode;

use amboss_i18n_catalog::read_locales;
use shells::{LayerFiles, SHELLS, Shell};

mod classify;
mod shells;
#[cfg(test)]
mod tests;

/// The migrations, relative to the workspace root.
const MIGRATIONS_REL: &str = "app_wiring/migrations/sql_migrations";
/// The translation files, relative to the workspace root.
const LOCALES_REL: &str = "app_wiring/i18n/locales";
/// The app's core crate, relative to the workspace root: what crosses to
/// the shells is read from its source, as `generate_core_api` reads it.
const CORE_REL: &str = "app_core";
/// The schema's `.fbs`, relative to the workspace root: build output, which
/// `flatc` compiles into a shell's readers.
const SCHEMA_REL: &str = "target/schema/app.fbs";

/// The commands, each shell's flags among them.
fn usage() -> String {
    let i18n = SHELLS.iter().map(|shell| {
        let Shell {
            i18n_flag,
            i18n_help,
            ..
        } = shell;
        format!("  i18n {i18n_flag} <dir>: write the translations as {i18n_help}\n")
    });
    let schema = SHELLS.iter().map(|shell| {
        let Shell {
            schema_flag,
            schema_help,
            ..
        } = shell;
        format!(
            "  schema {schema_flag} <dir>: write the schema as {SCHEMA_REL} and {schema_help}\n"
        )
    });
    let commands: String = i18n.chain(schema).collect();
    format!(
        "usage: cargo xtask <command>\ncommands:\n{commands}  \
         draft-migration: draft an additive migration from the schema's drift\n  \
         render-icon [previewDir]: write the app icon, its web exports and the launch screens' assets"
    )
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let result = match args.first().map(String::as_str) {
        Some("i18n") => i18n(&args[1..]),
        Some("schema") => schema(&args[1..]),
        Some("draft-migration") => draft_migration(),
        Some("render-icon") => render_icon(&args[1..]),
        Some(other) => Err(format!("unknown command `{other}`\n{}", usage())),
        None => Err(usage()),
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(reason) => {
            eprintln!("xtask: {reason}");
            ExitCode::FAILURE
        }
    }
}

fn workspace_root() -> PathBuf {
    // The xtask crate's folder; its parent is the workspace's.
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .map_or_else(|| PathBuf::from("."), Path::to_path_buf)
}

/// The app icon and the launch screens: `xtask/icon/make_icon.swift` writes
/// them from `assets/icon/` (README → the app icon and the launch screens).
/// Swift because it reads the SVGs with Apple's frameworks and calls Icon
/// Composer's `ictool`; the script's arguments pass through (`[previewDir]`).
fn render_icon(args: &[String]) -> Result<(), String> {
    let script = workspace_root().join("xtask/icon/make_icon.swift");
    let status = std::process::Command::new("swift")
        .arg(&script)
        .args(args)
        .current_dir(workspace_root())
        .status()
        .map_err(|error| format!("cannot run `swift {}`: {error}", script.display()))?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("`swift {}` failed: {status}", script.display()))
    }
}

fn i18n(args: &[String]) -> Result<(), String> {
    let (shell, folder) = shell_and_folder(args, |shell| shell.i18n_flag)?;
    let catalog =
        read_locales(&workspace_root().join(LOCALES_REL)).map_err(|error| error.to_string())?;
    (shell.write_texts)(&catalog, LOCALES_REL, folder).map_err(|error| error.to_string())
}

fn schema(args: &[String]) -> Result<(), String> {
    let (shell, folder) = shell_and_folder(args, |shell| shell.schema_flag)?;
    let root = workspace_root();
    let layer = write_schema(&root, shell, folder)?;
    println!("wrote {SCHEMA_REL} and {}", layer.display());
    Ok(())
}

/// The shell whose flag, as `flag` reads it, and the folder `args` name.
fn shell_and_folder(
    args: &[String],
    flag: fn(&Shell) -> &'static str,
) -> Result<(&'static Shell, &Path), String> {
    let [named, folder] = args else {
        return Err(usage());
    };
    let shell = SHELLS
        .iter()
        .find(|shell| flag(shell) == named)
        .ok_or_else(usage)?;
    Ok((shell, Path::new(folder)))
}

/// The app's schema with the phrases' part (`Catalog::schema_part`) as
/// `<root>/target/schema/app.fbs`, the typed layer of `shell` in `folder`;
/// the layer's path.
fn write_schema(root: &Path, shell: &Shell, folder: &Path) -> Result<PathBuf, String> {
    let catalog = read_locales(&root.join(LOCALES_REL)).map_err(|error| error.to_string())?;
    let phrases = catalog
        .schema_part()
        .map_err(|error| format!("the phrases' part of the schema: {error}"))?;
    let files = LayerFiles {
        core: &root.join(CORE_REL),
        fbs: &root.join(SCHEMA_REL),
        folder,
    };
    (shell.write_layer)(&files, phrases).map_err(|error| error.to_string())
}

fn draft_migration() -> Result<(), String> {
    let migrations = workspace_root().join(MIGRATIONS_REL);
    // The target is derived from the domain types, never a checked-in file.
    let target_sql = app_wiring::api::declared_schema();
    let current_sql =
        app_wiring::migrations::apply_migrations_to_memory_schema()?.join(";\n") + ";\n";
    match classify::classify_drift(&target_sql, &current_sql) {
        Ok(statements) if statements.is_empty() => {
            println!("schema is in sync");
            Ok(())
        }
        Ok(statements) => {
            let date = today();
            let path = migrations.join(format!(
                "V{:03}__auto_{date}.sql",
                next_migration_number(&migrations)?
            ));
            let body = format!(
                "-- Drafted by `cargo xtask draft-migration` on {date}.\n\
                 -- Review it before committing. Additive changes only.\n\
                 \n{}\n",
                statements.join("\n\n"),
            );
            std::fs::write(&path, body).map_err(|error| format!("{}: {error}", path.display()))?;
            println!("drafted {}", path.display());
            Ok(())
        }
        Err(reasons) => Err(format!(
            "non-additive schema drift, not drafted:\n{}\n\n\
             Hand-write a migration under `{MIGRATIONS_REL}`. A destructive change \
             takes two releases: first move the data off the old shape, then drop it.",
            reasons
                .iter()
                .map(|reason| format!("  * {reason}"))
                .collect::<Vec<_>>()
                .join("\n"),
        )),
    }
}

/// The next unused N of the folder's `V<N>__…sql`.
fn next_migration_number(folder: &Path) -> Result<u32, String> {
    let entries =
        std::fs::read_dir(folder).map_err(|error| format!("{}: {error}", folder.display()))?;
    let highest = entries
        .flatten()
        .filter_map(|entry| {
            let name = entry.file_name().to_string_lossy().into_owned();
            let digits: String = name
                .strip_prefix('V')?
                .chars()
                .take_while(char::is_ascii_digit)
                .collect();
            digits.parse::<u32>().ok()
        })
        .max()
        .unwrap_or(0);
    Ok(highest + 1)
}

fn today() -> String {
    let now = time::OffsetDateTime::now_utc();
    format!(
        "{:04}-{:02}-{:02}",
        now.year(),
        u8::from(now.month()),
        now.day()
    )
}
