//! The app's thin layer over Amboss's runtime (`runtime`), and what every
//! shell takes from the core – the generated API, the domain's types and
//! views, the texts – so that no shell depends on `app_core` itself.

pub mod logging;
pub mod runtime;

/// The app's migration set (`migrations/sql_migrations/`), for the schema
/// test and `cargo xtask draft-migration`.
pub use migrations;

/// The app's texts in every language (`i18n/locales/`): the phrases, their
/// wording for a shell that is Rust itself, and the phrase of each value
/// the domain tells.
pub use i18n;

/// The FlatBuffers a shell that speaks bytes reads and writes with: the
/// checked reader the core reads a shell's bytes with, and FlatBuffers'
/// builder. A Rust shell's typed layer names it (`app_wiring::flat`).
pub use amboss_core::flat;

pub mod api {
    pub use app_core::api::APP_ID;
    pub use app_core::api::declared_schema;
    pub use app_core::api::runtime_api;
    /// The shell-facing API: the commands a shell's events name, the
    /// queries and views it asks, the capabilities it wires.
    pub use app_core::api::shell_api;
    /// The domain's types and the views' – what the bridge mirrors.
    pub use app_core::{domain, views};
}
