use crate::classify::{classify_drift, normalize};

const BASE: &str = "CREATE TABLE foo (\n  id INTEGER PRIMARY KEY,\n  name TEXT NOT NULL\n);";

#[test]
fn in_sync_yields_empty_additive_vec() {
    let out = classify_drift(BASE, BASE).expect("in sync is additive-ok");
    assert!(out.is_empty(), "expected empty, got {out:?}");
}

#[test]
fn new_table_is_additive() {
    let target = format!("{BASE}\nCREATE TABLE bar (id INTEGER PRIMARY KEY, tag TEXT NULL);");
    let stmts = classify_drift(&target, BASE).expect("new table is additive");
    assert_eq!(stmts.len(), 1, "got {stmts:?}");
    assert!(
        normalize(&stmts[0]).contains("CREATE TABLE bar"),
        "expected CREATE TABLE bar, got {}",
        stmts[0]
    );
}

#[test]
fn new_nullable_column_is_additive() {
    let target = "CREATE TABLE foo (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        extra TEXT NULL
    );";
    let stmts = classify_drift(target, BASE).expect("nullable add is additive");
    assert_eq!(stmts.len(), 1, "got {stmts:?}");
    let n = normalize(&stmts[0]);
    assert!(n.starts_with("ALTER TABLE foo ADD COLUMN extra"), "got {n}");
}

#[test]
fn new_column_with_default_is_additive_even_if_not_null() {
    let target = "CREATE TABLE foo (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        extra INTEGER NOT NULL DEFAULT 0
    );";
    let stmts = classify_drift(target, BASE).expect("default-backed add is additive");
    assert_eq!(stmts.len(), 1);
    assert!(normalize(&stmts[0]).contains("ADD COLUMN extra"));
}

#[test]
fn new_not_null_column_without_default_is_refused() {
    let target = "CREATE TABLE foo (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        extra TEXT NOT NULL
    );";
    let reasons = classify_drift(target, BASE).expect_err("NOT NULL no default must fail");
    assert!(reasons.iter().any(|r| r.contains("extra")));
}

#[test]
fn dropping_a_table_is_non_additive() {
    let target = BASE;
    let current = format!("{BASE}\nCREATE TABLE bar (id INTEGER PRIMARY KEY);");
    let reasons = classify_drift(target, &current).expect_err("table drop must fail");
    assert!(
        reasons.iter().any(|r| r.contains("`bar`")),
        "got {reasons:?}"
    );
}

#[test]
fn changing_column_type_is_non_additive() {
    let target = "CREATE TABLE foo (
        id INTEGER PRIMARY KEY,
        name BLOB NOT NULL
    );";
    let reasons = classify_drift(target, BASE).expect_err("type change must fail");
    assert!(
        reasons.iter().any(|r| r.contains("name")),
        "got {reasons:?}"
    );
}

#[test]
fn dropping_a_column_is_non_additive() {
    let target = "CREATE TABLE foo (id INTEGER PRIMARY KEY);";
    let reasons = classify_drift(target, BASE).expect_err("column drop must fail");
    assert!(
        reasons.iter().any(|r| r.contains("name")),
        "got {reasons:?}"
    );
}

#[test]
fn new_index_is_additive() {
    let current = BASE;
    let target = format!("{BASE}\nCREATE INDEX foo_name ON foo (name);");
    let stmts = classify_drift(&target, current).expect("new index is additive");
    assert_eq!(stmts.len(), 1);
    assert!(normalize(&stmts[0]).contains("CREATE INDEX foo_name"));
}

#[test]
fn dropping_an_index_is_non_additive() {
    let target = BASE;
    let current = format!("{BASE}\nCREATE INDEX foo_name ON foo (name);");
    let reasons = classify_drift(target, &current).expect_err("index drop must fail");
    assert!(reasons.iter().any(|r| r.contains("foo_name")));
}

#[test]
fn check_constraint_change_is_non_additive() {
    let current = "CREATE TABLE foo (
        id INTEGER PRIMARY KEY,
        kind TEXT NOT NULL,
        CHECK (kind IN ('A', 'B'))
    );";
    let target = "CREATE TABLE foo (
        id INTEGER PRIMARY KEY,
        kind TEXT NOT NULL,
        CHECK (kind IN ('A', 'B', 'C'))
    );";
    let reasons = classify_drift(target, current).expect_err("CHECK change must fail");
    assert!(
        reasons.iter().any(|r| r.contains("constraints")),
        "got {reasons:?}"
    );
}
