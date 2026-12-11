//! The app's migration set, a crate of `app_wiring`.
//!
//! The SQL under `sql_migrations/` is the persisted models' schema as the
//! generated `declared_schema()` asks for it (a test pins the two). The
//! runtime applies it at the start (refinery's [`runner`], run by
//! `app_wiring` through Amboss's `run_refinery`, which says why it did not
//! run), so no shell wires migrations itself. Before the first
//! release a model's migration is edited in place; after it a change is
//! a new migration (`just gen-migration` drafts an additive one).

use rusqlite::Connection;

mod embedded {
    // Resolved relative to the crate root.
    refinery::embed_migrations!("sql_migrations");
}

/// The embedded migrations as refinery runs them, in order: what the
/// runtime runs at the start (`app_wiring`'s, through Amboss's
/// `run_refinery`).
pub fn runner() -> refinery::Runner {
    embedded::migrations::runner()
}

/// Runs every embedded migration against `conn`, in order. The error is a
/// string: for the schema's own tools ([`apply_migrations_to_memory_schema`]).
pub fn apply_migrations(conn: &mut Connection) -> Result<(), String> {
    runner()
        .run(conn)
        .map(|_| ())
        .map_err(|error| format!("migration error: {error}"))
}

/// The schema the migrations build, on a fresh in-memory database: one
/// `CREATE …` per row of `sqlite_master` (without SQLite's and refinery's
/// own), ordered by type and name. For the schema test and
/// `cargo xtask draft-migration`.
pub fn apply_migrations_to_memory_schema() -> Result<Vec<String>, String> {
    let mut connection = Connection::open_in_memory().map_err(|error| error.to_string())?;
    connection
        .execute_batch("PRAGMA foreign_keys = ON;")
        .map_err(|error| error.to_string())?;
    apply_migrations(&mut connection)?;
    let mut statement = connection
        .prepare(
            "SELECT sql
             FROM sqlite_master
             WHERE sql IS NOT NULL
               AND name NOT LIKE 'sqlite_%'
               AND name NOT LIKE 'refinery_%'
             ORDER BY type, name",
        )
        .map_err(|error| error.to_string())?;
    let rows = statement
        .query_map([], |row| row.get::<_, String>(0))
        .map_err(|error| error.to_string())?;
    Ok(rows.filter_map(Result::ok).collect())
}
