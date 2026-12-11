//! The shells' bridge: Amboss's native byte transport (`amboss_shell_ffi`)
//! over `app_wiring`'s runtime, one library for every shell. One object,
//! [`NativeRuntime`] ([`runtime`]), reached through the C ABI of
//! `amboss_shell.h` (Swift, and Dart through `dart:ffi`) and, with the
//! feature `android`, the JNI entries of Kotlin's `NativeShell`: the
//! lifecycle, an event emitted, a view pulled and a query asked as
//! FlatBuffers bytes – the shell's typed layer writes and reads them
//! (`cargo xtask schema`) –, the stale views' kinds and the unhandled
//! errors as callbacks; a refused event's bytes ([`refusal`]). Nothing of
//! the domain is named here: the schema is the generator's.

// A panic here takes the app down: every failure is a value.
#![cfg_attr(
    not(test),
    deny(
        clippy::unwrap_used,
        clippy::expect_used,
        clippy::panic,
        clippy::indexing_slicing
    )
)]

pub mod refusal;
pub mod runtime;

pub use runtime::NativeRuntime;

amboss_shell_ffi::export_shell!(NativeRuntime);
