//! SQL statement parser + drift classifier for the auto-migration tool.
//!
//! Scope: SQLite DDL of the shape used in this repo — `CREATE TABLE name (…)`
//! with ordered columns followed by optional table-level constraints
//! (`PRIMARY KEY (…)`, `CHECK (…)`, `FOREIGN KEY (…)`), and `CREATE INDEX`
//! statements. No TRIGGER / VIEW / virtual tables; those panic with an ask to
//! hand-write the migration.
//!
//! The top-level entry point `classify_drift` is a pure function of two SQL
//! strings so it is straightforward to unit-test.

use std::collections::{BTreeMap, BTreeSet};

/// Classify the drift between the target schema and the migrations-produced
/// schema.
///
/// Returns `Ok(stmts)` with the SQL statements that a new migration should
/// contain (empty vec means no drift). Returns `Err(reasons)` with one string
/// per non-additive change if any such change is present.
pub fn classify_drift(target_sql: &str, current_sql: &str) -> Result<Vec<String>, Vec<String>> {
    let target = parse_schema(target_sql);
    let current = parse_schema(current_sql);

    let mut additive: Vec<String> = Vec::new();
    let mut reasons: Vec<String> = Vec::new();

    // Tables.
    for (name, t_table) in &target.tables {
        if let Some(c_table) = current.tables.get(name) {
            diff_table(name, c_table, t_table, &mut additive, &mut reasons);
        } else {
            additive.push(t_table.raw_create.trim().to_string() + ";");
        }
    }
    for name in current.tables.keys() {
        if !target.tables.contains_key(name) {
            reasons.push(format!(
                "table `{name}` dropped — write a two-release migration: release N adds the \
                 replacement shape and copies data, release N+1 drops `{name}`.",
            ));
        }
    }

    // Indexes.
    for (name, t_idx) in &target.indexes {
        if let Some(c_idx) = current.indexes.get(name) {
            if normalize(&c_idx.raw) != normalize(&t_idx.raw) {
                reasons.push(format!(
                    "index `{name}` definition changed — drop + re-create by hand.",
                ));
            }
        } else {
            additive.push(t_idx.raw.trim().to_string() + ";");
        }
    }
    for name in current.indexes.keys() {
        if !target.indexes.contains_key(name) {
            reasons.push(format!(
                "index `{name}` dropped — write a DROP INDEX migration by hand."
            ));
        }
    }

    if !reasons.is_empty() {
        return Err(reasons);
    }
    Ok(additive)
}

fn diff_table(
    name: &str,
    current: &Table,
    target: &Table,
    additive: &mut Vec<String>,
    reasons: &mut Vec<String>,
) {
    // PK columns must match exactly (set equality).
    let c_pk: BTreeSet<&str> = current.pk_columns.iter().map(String::as_str).collect();
    let t_pk: BTreeSet<&str> = target.pk_columns.iter().map(String::as_str).collect();
    if c_pk != t_pk {
        reasons.push(format!(
            "table `{name}`: primary key changed (current {:?} vs target {:?}) — hand-write a \
             table-rebuild migration.",
            c_pk, t_pk,
        ));
    }

    // Table-level constraint set (CHECK / FK) equality — opaque string compare.
    let c_cons: BTreeSet<&str> = current.constraints.iter().map(String::as_str).collect();
    let t_cons: BTreeSet<&str> = target.constraints.iter().map(String::as_str).collect();
    if c_cons != t_cons {
        let added: Vec<&&str> = t_cons.difference(&c_cons).collect();
        let removed: Vec<&&str> = c_cons.difference(&t_cons).collect();
        reasons.push(format!(
            "table `{name}`: table-level constraints changed — added {:?}, removed {:?}. \
             CHECK/FK changes (even loosening) must be hand-written via a table rebuild.",
            added, removed,
        ));
    }

    // Columns: by name.
    let c_cols: BTreeMap<&str, &Column> = current
        .columns
        .iter()
        .map(|c| (c.name.as_str(), c))
        .collect();
    let t_cols: BTreeMap<&str, &Column> = target
        .columns
        .iter()
        .map(|c| (c.name.as_str(), c))
        .collect();

    // Columns dropped.
    for cname in c_cols.keys() {
        if !t_cols.contains_key(cname) {
            reasons.push(format!(
                "table `{name}`: column `{cname}` dropped — stage it: release N stops writing \
                 `{cname}` and migrates dependents, release N+1 drops the column.",
            ));
        }
    }

    for (cname, t_col) in &t_cols {
        if let Some(c_col) = c_cols.get(cname) {
            if !columns_equal(c_col, t_col) {
                reasons.push(format!(
                    "table `{name}`: column `{cname}` changed (type / NOT NULL / DEFAULT \
                     differ) — SQLite requires a table-rebuild migration, hand-write it.",
                ));
            }
        } else {
            // New column. Additive only if it is NULL-able or has a DEFAULT.
            if !t_col.not_null || t_col.default.is_some() {
                additive.push(format!(
                    "ALTER TABLE {name} ADD COLUMN {};",
                    t_col.raw_decl.trim(),
                ));
            } else {
                reasons.push(format!(
                    "table `{name}`: new column `{cname}` is NOT NULL without DEFAULT — \
                     either mark it NULL, add a DEFAULT, or hand-write a migration that \
                     backfills values.",
                ));
            }
        }
    }
}

fn columns_equal(a: &Column, b: &Column) -> bool {
    a.type_name.eq_ignore_ascii_case(&b.type_name)
        && a.not_null == b.not_null
        && a.default.as_deref().map(str::trim) == b.default.as_deref().map(str::trim)
        && normalize(&a.inline_constraints) == normalize(&b.inline_constraints)
}

// -----------------------------------------------------------------------------
// Parser
// -----------------------------------------------------------------------------

#[derive(Default)]
pub struct Schema {
    pub tables: BTreeMap<String, Table>,
    pub indexes: BTreeMap<String, Index>,
}

pub struct Table {
    pub raw_create: String,
    pub columns: Vec<Column>,
    pub pk_columns: Vec<String>,
    pub constraints: Vec<String>,
}

pub struct Column {
    pub name: String,
    pub type_name: String,
    pub not_null: bool,
    pub default: Option<String>,
    pub inline_pk: bool,
    /// Anything after type/NOT NULL/DEFAULT we didn't pull apart — REFERENCES,
    /// inline CHECK, etc. Compared as a normalized string.
    pub inline_constraints: String,
    /// Raw column declaration, suitable for use in ADD COLUMN.
    pub raw_decl: String,
}

pub struct Index {
    pub raw: String,
}

fn parse_schema(sql: &str) -> Schema {
    let mut schema = Schema::default();
    for stmt in split_statements(sql) {
        let s = stmt.trim();
        if s.is_empty() {
            continue;
        }
        let up = s.to_ascii_uppercase();
        if up.starts_with("CREATE TRIGGER")
            || up.starts_with("CREATE VIEW")
            || up.starts_with("CREATE VIRTUAL")
        {
            panic!(
                "xtask draft-migration does not understand `{}` — hand-write this migration.",
                first_line(s),
            );
        }
        if up.starts_with("CREATE TABLE") {
            let table = parse_create_table(s);
            schema.tables.insert(table_name(s), table);
        } else if up.starts_with("CREATE INDEX") || up.starts_with("CREATE UNIQUE INDEX") {
            let name = index_name(s);
            schema.indexes.insert(name, Index { raw: s.to_string() });
        } else {
            eprintln!(
                "xtask draft-migration: parser does not understand this statement — \
                 hand-write the migration:\n  {}",
                first_line(s),
            );
            std::process::exit(1);
        }
    }
    schema
}

fn first_line(s: &str) -> String {
    s.lines().next().unwrap_or("").trim().to_string()
}

/// Extract the table name from `CREATE TABLE [IF NOT EXISTS] name (…)`.
fn table_name(s: &str) -> String {
    let after = s
        .trim_start_matches(|c: char| c.is_ascii_whitespace())
        .strip_prefix("CREATE")
        .unwrap_or(s);
    // Find the identifier that precedes '('.
    let paren = after.find('(').expect("CREATE TABLE without (");
    let head = &after[..paren];
    head.split_ascii_whitespace()
        .last()
        .expect("identifier before (")
        .trim_matches(|c: char| c == '"' || c == '`' || c == '[' || c == ']')
        .to_string()
}

fn index_name(s: &str) -> String {
    // CREATE [UNIQUE] INDEX name ON table (...)
    let toks: Vec<&str> = s.split_ascii_whitespace().collect();
    // Find token after "INDEX".
    for (i, t) in toks.iter().enumerate() {
        if t.eq_ignore_ascii_case("INDEX")
            && let Some(name) = toks.get(i + 1)
        {
            return name
                .trim_matches(|c: char| c == '"' || c == '`' || c == '[' || c == ']')
                .to_string();
        }
    }
    panic!("CREATE INDEX without a name: {s}");
}

fn parse_create_table(s: &str) -> Table {
    // Find the outer parenthesized body.
    let open = s.find('(').expect("CREATE TABLE without (");
    let close = s.rfind(')').expect("CREATE TABLE without )");
    assert!(close > open, "malformed CREATE TABLE");
    let body = &s[open + 1..close];

    let mut columns: Vec<Column> = Vec::new();
    let mut pk_columns: Vec<String> = Vec::new();
    let mut constraints: Vec<String> = Vec::new();

    for entry in split_top_level_commas(body) {
        let entry = entry.trim();
        if entry.is_empty() {
            continue;
        }
        let up = entry.to_ascii_uppercase();
        if up.starts_with("PRIMARY KEY") {
            pk_columns = extract_paren_list(entry);
            constraints.push(normalize(entry));
        } else if up.starts_with("CHECK")
            || up.starts_with("FOREIGN KEY")
            || up.starts_with("UNIQUE")
            || up.starts_with("CONSTRAINT")
        {
            constraints.push(normalize(entry));
        } else {
            let col = parse_column(entry);
            if col.inline_pk {
                pk_columns.push(col.name.clone());
            }
            columns.push(col);
        }
    }

    Table {
        raw_create: s.to_string(),
        columns,
        pk_columns,
        constraints,
    }
}

fn parse_column(decl: &str) -> Column {
    // `<name> <type> [modifiers…]`
    let raw_decl = decl.trim().to_string();
    let mut iter = decl.split_ascii_whitespace();
    let name = iter
        .next()
        .expect("column decl has at least a name")
        .trim_matches(|c: char| c == '"' || c == '`' || c == '[' || c == ']')
        .to_string();
    let type_name = iter.next().unwrap_or("").to_string();
    let rest_start = decl
        .find(&type_name)
        .map(|i| i + type_name.len())
        .unwrap_or(decl.len());
    let rest = decl[rest_start..].trim();

    let up = rest.to_ascii_uppercase();
    let not_null = up.contains("NOT NULL");
    let inline_pk = up.contains("PRIMARY KEY");
    // Crude DEFAULT extraction: find `DEFAULT`, take the following token/expr
    // up to the next known keyword. Enough for literals and simple exprs.
    let default = extract_default(rest);

    // Everything else (REFERENCES, inline CHECK, COLLATE, etc.) lumped as
    // `inline_constraints` for string equality.
    let inline_constraints = rest.to_string();

    Column {
        name,
        type_name,
        not_null,
        default,
        inline_pk,
        inline_constraints,
        raw_decl,
    }
}

fn extract_default(rest: &str) -> Option<String> {
    let up = rest.to_ascii_uppercase();
    let idx = up.find("DEFAULT")?;
    let tail = rest[idx + "DEFAULT".len()..].trim_start();
    // Grab either a parenthesized expression or a single token.
    if let Some(stripped) = tail.strip_prefix('(') {
        let mut depth = 1;
        for (i, ch) in stripped.char_indices() {
            match ch {
                '(' => depth += 1,
                ')' => {
                    depth -= 1;
                    if depth == 0 {
                        return Some(format!("({})", &stripped[..i]));
                    }
                }
                _ => {}
            }
        }
        None
    } else {
        let end = tail
            .find(|c: char| c.is_ascii_whitespace())
            .unwrap_or(tail.len());
        Some(tail[..end].to_string())
    }
}

fn extract_paren_list(s: &str) -> Vec<String> {
    let Some(open) = s.find('(') else {
        return Vec::new();
    };
    let Some(close) = s.rfind(')') else {
        return Vec::new();
    };
    s[open + 1..close]
        .split(',')
        .map(|p| {
            p.trim()
                .split_ascii_whitespace()
                .next()
                .unwrap_or("")
                .trim_matches(|c: char| c == '"' || c == '`' || c == '[' || c == ']')
                .to_string()
        })
        .filter(|x| !x.is_empty())
        .collect()
}

/// Split a comma-separated list ignoring commas inside parentheses.
fn split_top_level_commas(s: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut depth = 0i32;
    let mut cur = String::new();
    for ch in s.chars() {
        match ch {
            '(' => {
                depth += 1;
                cur.push(ch);
            }
            ')' => {
                depth -= 1;
                cur.push(ch);
            }
            ',' if depth == 0 => {
                out.push(std::mem::take(&mut cur));
            }
            _ => cur.push(ch),
        }
    }
    if !cur.trim().is_empty() {
        out.push(cur);
    }
    out
}

/// Strip `-- …` line comments, split on `;`.
fn split_statements(sql: &str) -> Vec<String> {
    let stripped: String = sql
        .lines()
        .map(|line| match line.find("--") {
            Some(i) => &line[..i],
            None => line,
        })
        .collect::<Vec<_>>()
        .join("\n");
    stripped
        .split(';')
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .collect()
}

/// Collapse whitespace runs to single spaces, trim.
pub fn normalize(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut prev_space = true;
    for ch in input.chars() {
        if ch.is_whitespace() {
            if !prev_space {
                out.push(' ');
                prev_space = true;
            }
        } else {
            out.push(ch);
            prev_space = false;
        }
    }
    out.trim().to_string()
}
