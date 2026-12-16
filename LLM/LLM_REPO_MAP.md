# LLM_REPO_MAP.md — MyApp

The layout of this repository and where to look. Imported into every
session.

## Amboss

This app is built on Amboss (the sibling checkout `../amboss`): the
logic once, in pure Rust; thin shells per platform. The rules every
Amboss app follows — what each layer may do and depend on, how commands,
queries and events flow, the async rules, the storage shapes the
generator supports, who owns generated code — are Amboss's:

- `../amboss/LLM_AMBOSS_APP_RULES.md` — imported by `AGENTS.md` into
  every session. If a request would break a rule there, refuse and say
  why.
- `../amboss/LLM_AMBOSS_APP_PATTERNS.md` — read the section of the area
  a task touches (its table says which).
- `../amboss/README.md` — the mechanisms in full.

## Layout

```
app_core/                 the domain: pure, no IO, no async, no clock
  src/domain/             the models: state, commands, queries
  src/views/              the views: one function per information need
  src/api/                the generated API, nothing hand-written
  presentation/           what the shells take from the core to present
                          the app: its constants, its shell functions
  <sub-crate>/            a pure library a model calls; depends on no model
app_wiring/               the app's configuration of Amboss's runtime
  migrations/             the SQL migrations
  i18n/                   the texts, one catalog for every shell: per
                          language the core's and the shells' file
  myapp_shell_bridge/     the bridge every shell links: Amboss's native
                          transport over the runtime, the core in bytes
shells/                   UI only: emit events, show views
  shell_swift_ui/         iOS and Mac, SwiftUI
  shell_kotlin/           Android, Kotlin + Compose
  shell_flutter/          iOS and Android, Flutter: dart:ffi on the
                          bridge's C ABI, the bridge built by its hook
  shell_cli/              a REPL on mock capabilities
  rust_shell_client/      the CLI's and the tests' hold on the core, in bytes
tests/shell_integration_tests/   scenarios against the real core
xtask/                    the repository's tools; src/shells/ a shell's part each
assets/icon/              the app icon's and the launch screens' design sources
nix/                      each platform's toolchain, a file each
plan/, todo.md            todos, decisions, finished work
LLM/, AGENTS.md           the rules for LLM agents
```

A part is there once its first task made it; `Cargo.toml`'s `members`
says which crates exist.

## Consult by topic

| For questions about…                          | Where to look                                                  |
|-----------------------------------------------|----------------------------------------------------------------|
| domain logic, commands, queries               | `app_core/src/domain/` · `LLM/LLM_AREA_PATTERNS.md` → Domain   |
| the runtime, persistence, migrations          | `app_wiring/` · `LLM/LLM_AREA_PATTERNS.md` → Wiring            |
| the bridge surface                            | `app_wiring/myapp_shell_bridge/` · `LLM/LLM_AREA_PATTERNS.md` → Bridge |
| the iOS and Mac UI                            | `shells/shell_swift_ui/` · `LLM/LLM_AREA_PATTERNS.md` → SwiftUI <!-- shell:swift_ui --> |
| the Android UI                                | `shells/shell_kotlin/` · `LLM/LLM_AREA_PATTERNS.md` → Compose <!-- shell:kotlin --> |
| the Flutter UI                                | `shells/shell_flutter/` · `LLM/LLM_AREA_PATTERNS.md` → Flutter <!-- shell:flutter --> |
| a start that failed, its screen               | `LLM/LLM_AREA_PATTERNS.md` → Bridge, each shell's section      |
| what a platform does (a capability)           | the Amboss repository, `capabilities/`                         |
| the generator, the runtime                    | the Amboss repository, `generator/`, `runtime/`                |
| end-to-end scenarios                          | `tests/shell_integration_tests/`                               |
| the Rust shells' client (the CLI, the tests)  | `shells/rust_shell_client/` · `LLM/LLM_AREA_PATTERNS.md` → Rust shells |
| build recipes                                 | `justfile`, `xtask/`                                           |
| the toolchain                                 | `flake.nix`, `rust-toolchain.toml`                             |
| plans, decisions                              | `plan/`, `todo.md`                                             |
| external docs                                 | `LLM/LLM_REFERENCES.md`                                        |
| a device test round                           | `LLM/LLM_PROJECT_USER_TESTING.md`                              |

## Entry points

- `app_core/src/api/mod.rs` — `#[generate_core_api]`: which models,
  effects, views and order groups the app has.
- `app_core/src/domain/app_model.rs` — the app's own model; its
  `app_started` is what the start fires (`app_wiring/src/runtime/start.rs`).
- `app_wiring/src/runtime/executor.rs` — the runtime: load, activate,
  the app's facts (start, background, resume), the jobs.
- `app_wiring/myapp_shell_bridge/src/runtime.rs` — `NativeRuntime`, the
  runtime every shell holds through Amboss's native transport
  (`amboss_shell_ffi`: the C ABI of `amboss_shell.h`, the JNI entries);
  what crosses is the schema's bytes (`target/schema/app.fbs`), which
  each shell's typed layer writes and reads (`cargo xtask schema`) – the
  open message too (`app_core/src/domain/open.rs`), and the open's
  answer: the app's constants and the first views.
- `app_core/presentation/src/constants.rs` — the app's constants
  (`#[amboss::shell_start]`): the tokens every shell's theme takes from
  the core.
<!-- >>> shell:swift_ui -->
- `shells/shell_swift_ui/MyApp/MyAppApp.swift`, `Core/CoreClient.swift`
  — the iOS and Mac app's boot and its hold on the core.
<!-- <<< shell:swift_ui -->
<!-- >>> shell:kotlin -->
- `shells/shell_kotlin/app/src/main/java/app/myapp/MainActivity.kt`,
  `core/CoreClient.kt` — the same on Android.
<!-- <<< shell:kotlin -->
<!-- >>> shell:flutter -->
- `shells/shell_flutter/lib/main.dart`, `lib/core/native_core_bridge.dart`,
  `lib/core/core_client.dart` — the same in Flutter: its boot, its
  `dart:ffi` hold on the bridge (`lib/core/native_shell.dart` binds the
  C ABI), its client.
<!-- <<< shell:flutter -->
- Each shell's start-failed screen and what
  it tells (`StartFailure`, per shell; `StartFailed` in
  `rust_shell_client`, which the CLI prints): the core's start-failed
  rule, `app_core/presentation/src/start_failed.rs`.
- `shells/shell_cli/src/main.rs` — the REPL.
- `shells/rust_shell_client/src/lib.rs` — `Client`, the Rust shells'
  hold on the core; its `build.rs` writes the schema's Rust typed layer.

<!-- >>> sample -->
## The sample app

A todo list in every shell, to look at and then replace or remove
(`just remove-sample`). Its files carry `todo` in their names; the files
that list it (`api/mod.rs`, `domain/mod.rs`, `views/mod.rs`,
`presentation/src/lib.rs`, the `.ftl` catalogs of both kinds, the CLI's `main.rs`,
each shell's `RootScreen`) are rewritten to their empty forms by
`xtask/remove_sample.sh`. The bridge's shell function call stays: Amboss
generates the dispatcher in every app. A new general file holds no
sample code.
<!-- <<< sample -->
