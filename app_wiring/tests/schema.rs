//! The migrations, applied in order, build the schema the models ask for
//! (`declared_schema()`, from each model's generated `SQL_SCHEMA`). Before
//! the first release a model's change is folded into its migration; after
//! it `cargo xtask draft-migration` drafts an additive one.

use std::collections::BTreeSet;

use app_wiring::api::declared_schema;
use app_wiring::migrations::apply_migrations_to_memory_schema;

/// Whitespace collapsed to single spaces: SQL does not care, a comparison
/// does.
fn normalized(sql: &str) -> String {
    sql.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// The statements of a SQL text, its `--` comments left out.
fn statements(sql: &str) -> BTreeSet<String> {
    sql.lines()
        .map(|line| line.split("--").next().unwrap_or_default())
        .collect::<Vec<_>>()
        .join("\n")
        .split(';')
        .map(normalized)
        .filter(|statement| !statement.is_empty())
        .collect()
}

// Scenario: the migrated schema equals what the models declare.
#[test]
fn the_migrations_build_the_declared_schema() {
    let migrated: BTreeSet<String> = apply_migrations_to_memory_schema()
        .unwrap()
        .iter()
        .map(|sql| normalized(sql))
        .collect();
    assert_eq!(
        statements(&declared_schema()),
        migrated,
        "the migrations drifted from declared_schema(); print it with\n  \
         cargo test -p app_wiring --test schema -- --ignored print_declared_schema --nocapture"
    );
}

// Not a check – a tool: the declared schema, paste-ready for a migration.
#[test]
#[ignore = "prints the declared schema"]
fn print_declared_schema() {
    println!("{}", declared_schema());
}
