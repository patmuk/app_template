//! What a shell opens the app with: the platform's answers the start needs
//! before any runtime exists. Every shell's typed layer writes it
//! (`ShellOpen.message`), the bridge reads it back
//! (`runtime_api::open_from_flat`); a field added here is a value every
//! shell hands in.

/// The app's open message (`#[amboss::shell_open]`).
#[amboss::shell_open]
#[derive(Debug, Clone, PartialEq)]
pub struct Open {
    /// The SQLite file the app's state lives in, created when missing.
    pub db_path: String,
}
