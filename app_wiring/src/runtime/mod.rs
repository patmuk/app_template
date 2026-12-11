//! The app's wiring of the Amboss runtime (`amboss_runtime`): the runtime
//! runs steps, follow-ups, queries, jobs and the saving for any generated
//! app; what is this app's – which command each lifecycle fact fires and
//! what the runtime does around it, which command recovers which reloaded
//! model, its migrations – lives here; what every bridge runs it with is
//! `shell` ([`ShellRuntime`]); what a shell that holds the runtime itself
//! takes besides its byte calls is `bytes_shell` ([`StaleViews`]).

mod bytes_shell;
mod executor;
mod shell;
mod start;
/// What a shell that speaks bytes is handed: a pull's answer, the bytes
/// given away, the digest it holds.
pub use amboss_runtime::{Pulled, ShellBytes, ViewDigest};
pub use bytes_shell::{ReceivedEvent, ShellCapabilities, StaleViews};
pub use executor::*;
pub use shell::{
    Answer, Finished, ShellListener, ShellRuntime, failed_open_answer, stale_view_kinds,
};
