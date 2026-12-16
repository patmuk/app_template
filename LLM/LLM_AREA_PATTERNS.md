# LLM_AREA_PATTERNS.md — MyApp

Per-area patterns and gotchas of THIS app, read by area as
`LLM/LLM_REPO_MAP.md`'s table says. What holds for every Amboss app is
in the Amboss repository; what holds for every project in the general
rules.

## Domain

- `AppModel` (`app_model.rs`) is the app's own: its `#[internal]
  app_started` is what the start fires; an app's start work and the
  other models' start commands (as follow-ups) go there.
- Amboss builds no app without a model; every field of a model carries
  `#[persist]` (the persisted ones match one of the four shapes) or
  `#[ephemeral]`, and a model of `#[ephemeral]` fields only has no
  table; a model's typed error enum may be empty.
- A unit test hands a command `test_clock::At(ms)`: Amboss's mock clock
  runs on with real time.
- What every shell takes from the core to present the app lives in the
  model-free sub-crate `app_core/presentation`
  (Amboss's README, "Shell functions"; `amboss_shell_ffi`'s README, "The
  open's answer"):
  - the app's constants, `constants()` (`#[amboss::shell_start]`): the
    palette, the screen's spacing, the app's name. They come with the
    open's answer, a failed open's too; no shell keeps a copy. A token
    every shell shares is a field there; one platform's own stays in its
    theme. A struct of fixed-size fields (`Palette`, `Swatch`) crosses
    inline.
  - shell functions (`#[amboss::shell_fn]`): pure functions a shell calls
    synchronously, on its own thread, without the runtime – a rule a
    model holds that a screen asks while the user types. The model calls
    the same function, so the rule is written once. Not for what depends
    on a model (a view's field) nor for a constant.
- A command's or a query's argument that has a rule – a value the user
  typed – is a type of its own, never a plain `String` the command
  checks: `#[amboss::validated(by = try_new)]`, its fields private, made
  only by its validating constructor (the fields' values in their order,
  owned, to `Result<Self, E>`, `E: Display + Send + Sync`); the command
  takes the type. The core builds it with that function as it reads the
  shell's bytes, so a refused value calls no command: it is the shell's
  `ProcessingError::RefusedArgument { field, reason, refusal }`, worded
  in `app_wiring/i18n`'s `refusal` by the error's type
  (`refusal.error::<E>()`). The shells build the type through their
  typed layer; a rule a screen asks while the user types is a shell
  function over the same check, so the rule is in one place. Amboss's
  README, "A refused argument is worded as its command's refusal".
<!-- >>> sample -->
- The sample: `TodoModel` (hashmap of struct); `TodoTitle` the validated
  argument (`#[amboss::validated(by = try_new)]`), which `add` and
  `rename` take – a refused title is the read's `RefusedArgument`,
  `TodoModelProcessingError` holds `UnknownTodo` only; `toggle_done`,
  `rename` (`superseded`) and `delete` ordered per todo. Its title rule
  is `presentation::todo_title` (`checked_title`, which `TodoTitle::try_new`
  checks with; the shell function `title_refusal`; `TitleRefusal`, the
  error).
<!-- <<< sample -->

## Wiring

- A model's migration: `cargo xtask draft-migration` drafts an additive
  one; the schema test (`app_wiring/tests/schema.rs`)
  fails while the migrations and the declared schema differ.
- A refusal the user can answer is worded in `app_wiring/i18n`
  (`refusal`, one module per model; a refused argument by its
  `RefusedArgument` arm, the error read back by its type); numbers are
  `i64`.
- A language's texts are two files in `app_wiring/i18n/locales/`, an id
  in exactly one of them; a plain `<tag>.ftl` is refused.
  `<tag>.core.ftl` holds the phrases: what Rust names as a variant of
  `Phrase` (a refusal's phrase, a line the CLI prints, a test) and what
  crosses to a shell inside a view or an error – at most 255. A shell
  reads a phrase as its typed layer's `CorePhrase` and words it with
  `text`. `<tag>.shell.ftl` holds the texts a screen names itself (a
  title, a button), which never cross; `en.shell.ftl` is required. Swift
  and Kotlin name one by the generated `ShellPhrase`
  (`ShellPhrase.cancel.text`, `ShellPhrase_Cancel.text(context)`), Dart
  by gen-l10n's `AppLocalizations` (`l.cancel`), which holds both kinds;
  Rust words phrases only, so a text the CLI prints is a phrase.
- A value the domain tells that a view holds – a notice, a reason – is
  marked `#[amboss::worded]` in the core and crosses as its phrase
  (`CorePhrase`): its phrase in an exhaustive `match` of
  `app_wiring/i18n`, Amboss's generated `Phrasing` written with it and
  handed as `AppCapabilitiesImpl::new`'s last argument wherever the
  capabilities are built (the bridge, the CLI, the integration tests);
  the shells' schema holds the phrases' part already (`cargo xtask
  schema`). The pattern: Amboss's README, "A worded type crosses as its
  phrase", and `LLM_AMBOSS_APP_PATTERNS.md` → Texts.
- The integration harness (`tests/shell_integration_tests/src/lib.rs`)
  restarts on the same in-memory store and saves through `background()`.
<!-- >>> sample -->
- The sample tells nothing in a view: its refusals cross as a refused
  argument (`TodoTitle`'s, worded by `refusal`) and a shell function's
  value (`title_refusal`), which no worded type may be.
<!-- <<< sample -->

## Bridge

- `myapp_shell_bridge` is generic: `NativeRuntime` is Amboss's
  `BytesRuntime` over `ShellRuntime`, `export_shell!` exports it. An
  event, a view, a query cross as the schema's bytes; a new model or
  view needs nothing here, only `cargo xtask schema` (the recipes) for
  the shells' typed layers.
- A shell emits an event – it names one command and carries its
  arguments (an `EventMessage`, the typed layer's `<Model>Event`); the
  bridge's `receive_event` hands it to the runtime, which receives it
  (`ShellRuntime::receive_event`: decoded, numbered on its order key), calls
  its command and processes the outcome. A command is the model's
  function, never what a shell sends (Amboss's README; `amboss_shell_ffi`'s
  README).
- A shell opens the app with its open message: `app_core`'s `Open`
  (`domain/open.rs`, `#[amboss::shell_open]`: the database's path),
  written by the typed layer's `ShellOpen.message`, read by
  `NativeRuntime::open` (`runtime_api::open_from_flat`). What else the
  start needs from the platform is a field there.
- The open names the views of the first screen (`ShellOpen.views`, each
  shell's `RootScreen`'s list) and is answered with an `OpenAnswer`: the
  app's constants and those views' bytes and digests
  (`ShellRuntime::open_answer`), where the shell's `PulledView`s start.
  The open starts no job: they start at `start`, so a shell that listens
  right after the open misses no stale notice.
- A refusal crosses as a `PhraseMessage` (status refused), any other
  failure as an `ErrorMessage` – the error, and the core's text of it
  (`message`), which a shell shows or logs, never the error's value. An
  open message the core cannot read, a database that does not open or a
  view named that cannot be pulled fail the open: its answer holds the
  constants and the error's text (`failed_open_answer`), which the
  start-failed screen shows in the app's tokens; only an open not made
  at all answers with a reason alone.
- A failed open says why (Amboss's `OpenFailure`, read off what failed:
  `LoadedRuntime::new` answers `OpenFailed`, the migrations'
  `MigrationFailure` through `run_refinery`, the store's through
  `store_failed`, a panic through `panicked_open`) and whether opening
  again may work (`may_open_again`); the error is `NotOpened`, worded
  with the reason. What every shell's start-failed screen tells by them
  is the core's rule, written once: the shell function
  `presentation::start_failed::start_help(reason, may_open_again)`,
  asked after the failed open (no runtime needed; `StartFailure`'s
  `help` per shell, `StartFailed::help` in Rust). It answers the
  instruction (`StartInstruction`, a phrase of the catalog each, which
  every shell words) and the actions (`StartAction`): free space
  (`StorageFull`), restart or check the permissions (`NoAccess`), start
  fresh (`Unreadable`), update the app (`NewerVersion`), report a bug
  (`ShellMistake`, `Panicked`, an open not made), the generic line
  (`Other`); "Try again" only where `may_open_again`, "Start fresh" only
  for `Unreadable`. Under it the core's text, and "Copy error" always.
  Where the rule cannot be asked – the app's library not loaded, the call
  failed (logged) – the screen tells the error's line alone, with "Copy
  error". The screen scrolls when its text does not fit. The words are
  the catalog's (`start-failed-*`, `try-again`, `start-fresh`,
  `copy-error`, `start-fresh-confirm*`, `not-set-aside`, `cancel`).
- "Start fresh" asks first – the data is kept aside, not lost –, then
  sets the state aside off the main thread (the transport's
  `amboss_shell_set_aside`; the database and the
  files beside it renamed, nothing deleted) and opens again on an empty
  state. One open or set-aside at a time: a tap while one runs does
  nothing. A refusal is typed (`NotSetAside`'s kind): no state at the
  path opens again all the same, any other is shown on the screen and
  copied with the core's text. After a refused rename (`notRenamed`: the
  renames before it undone, but the files the text names) "Start fresh"
  is no longer offered.
- The bridge gives `NativeRuntime` its `call`
  (`runtime_api::call_shell_fn_with`: Amboss generates the dispatcher in
  every app, one without shell functions answers every kind as no
  function's): the typed layer's `ShellFns` over each shell's
  synchronous call.
- The transport's free does not write what is pending: a shell lets the
  runtime go only after `background` answered. The shells hold it for
  the process.

<!-- >>> shell:swift_ui -->
## SwiftUI

- The schema's typed layer is a module of its own (`MyAppCore`, its
  default isolation `nonisolated`: `app.swift` beside flatc's
  `app_generated.swift`), exported to every file with Amboss's
  `AmbossShell` by `Core/CoreAPI.swift`.
- A screen's state is an `@Observable` class holding
  `client.view(ViewKind.x.rawValue, initial) { try X([UInt8]($0)) }` (one
  Amboss `PulledView` per kind and arguments, shared) and the events
  it emits (`client.emit(XEvent.y(…))`), a refusal's `CorePhrase`
  beside them (`CoreError.refused`).
- The boot (`MyAppApp.swift`): `AmbossShellRuntime.open(message:views:)`
  naming `RootScreen.views`, the answer read as `OpenAnswer`, and
  `CoreClient(runtime:constants:opened:)`; a failed open's constants pad
  the start-failed screen. The core's tokens are `Theme.Core`
  (`client.theme`), the platform's the rest of `Theme`.
- A failed open is `CoreStart.notStarted(StartFailure)`, shown by
  `StartFailedScreen.swift`; `CoreLaunch` opens again (`tryAgain`) and
  sets the state aside (`startFresh`), one at a time – its open and
  set-aside are handed in (`init(open:setAside:)`; `init()` the app's).
  `MyAppTests/StartFailedTests.swift` tests the rule asked of the real
  core, its fallback, a call of no shell function, the real core's
  damaged state set aside and opened again, and a tap while an open or a
  set-aside runs (held stand-ins).
- A shell function: `ShellFns(call: AmbossShellRuntime.call)`, on the
  main actor; a screen's state takes it injectable.
- A test hands `CoreClient` a fake `ShellTransport` and its notices
  (`MyAppTests/FakeTransport.swift`, the test's constants); a view's
  bytes are written at the schema's slots with FlatBuffers' builder. The
  real core links into the hosted test target: opened as the app opens
  it, on a temporary database; its shell functions are called for real.
<!-- <<< shell:swift_ui -->

<!-- >>> shell:kotlin -->
## Compose

- A screen's state class over
  `client.view(ViewKind.X.value, initial) { X.fromBytes(it) }` (a
  `PulledView`; the screen collects its `value`) and
  `client.emit(XEvent.y(…))`, a refusal's `CorePhrase` from
  `CoreError.Refused`; the screen remembers it per client.
- The boot (`MainActivity.kt`'s `Core`):
  `AmbossShellRuntime.open(message, views)` naming `rootScreenViews`,
  `OpenAnswer.fromBytes`, `CoreClient(…, constants, opened)`. The core's
  tokens are `CoreTheme` (`client.theme`).
- A failed open is `CoreStart.NotStarted(StartFailure)`
  (`core/StartFailure.kt`), shown by `ui/StartFailedScreen.kt`; `Core`
  opens again (`tryAgain`) and sets the state aside (`startFresh`)
  through `CoreLaunch` (`MainActivity.kt`), one at a time – its open and
  set-aside are handed in. JVM tests: `core/StartFailureTest.kt` the
  rule's answer read and its fallback over a fake `ShellCall`,
  `CoreLaunchTest.kt` a tap while an open or a set-aside runs (held
  stand-ins); the real core's open and calls run on a device or the
  emulator only.
- A shell function: `ShellFns(AmbossShellRuntime::call)` (JNI, on the
  calling thread); a JVM test loads no native library, so a screen's
  state takes it injectable and a test hands it a fake `ShellCall`.
- A test hands `CoreClient` a fake `ShellTransport` and its
  `ShellNotices` (`core/FakeTransport.kt`, the buffers direct and
  read-only as the runtime's), the test's constants, scope and
  dispatcher;
  `android.util.Log` answers by default
  (`unitTests.isReturnDefaultValues`). The client runs in the test's
  `backgroundScope`: `testScheduler.runCurrent()` runs its work,
  `advanceUntilIdle()` does not.
<!-- <<< shell:kotlin -->

<!-- >>> shell:flutter -->
## Flutter

- The boot (`lib/main.dart`): `NativeCoreBridge.open(message, views:)`
  naming `RootScreen.views` answers with the bridge, the constants and
  the views (`NotStarted` with the failed open's constants);
  `CoreClient(bridge, constants:, opened:)`. The core's tokens are
  `CoreTheme` (`client.theme`); the Material scheme is made from its
  seed (`myAppTheme`).
- A failed open is `CoreNotStarted(StartFailure)`
  (`lib/core/start_failure.dart`, read off `NotStarted`'s `failure` and
  `mayOpenAgain`), shown by `lib/ui/start_failed_screen.dart`; `MyApp`
  opens again and sets the state aside (`NativeCoreBridge.setAside`, the
  C ABI's `amboss_shell_set_aside`). The typed layer's `CorePhrase` is
  read from bytes only, so the screen words a `StartInstruction` itself
  (`StartInstructionText`). `test/start_failed_screen_test.dart` tests
  the rule's screen per reason, its fallback, a long text and the
  confirmation, `test/start_again_test.dart` one open or set-aside at a
  time; the native tests set a damaged state aside and open again.
- A screen's state class over `client.view(ViewKind.x.value, initial,
  X.new)` (one `PulledView` per kind and arguments, the client's: a screen
  listens to it, never disposes it) and `client.emit(XEvent.y(…))`, a
  refusal's `CorePhrase` from `Refused` in a `ValueNotifier`; the screen
  makes it once and takes its `ShellFns` injectable. A screen's test hands
  it a `CoreClient` over a fake `CoreBridge`; `integration_test/` runs on
  the real core, over a database that stays between runs.
- A shell function: `ShellFns(NativeCoreBridge.call)`, a leaf `dart:ffi`
  call of `amboss_shell_call` on the calling isolate, its answer copied
  out of a buffer the isolate keeps.
- A unit test fakes `CoreBridge` (`test/core_client_test.dart`; the
  constants and a view's answer written with flatc's object builders);
  the native tests open the real core the build hook built for the host.
<!-- <<< shell:flutter -->

## Rust shells

- The CLI and the integration tests are shells like the others: they
  speak bytes to the core through `rust_shell_client`, over the
  `ShellRuntime` every bridge holds – without the jobs' thread
  (`ShellRuntime::without_job_thread`): the shell runs what is due
  itself (`client.run_due_jobs()`). Its `build.rs`
  writes the schema's Rust typed layer (`layer`) from `app_core`'s
  source and the catalogs – no tool runs, it reads and writes with
  `app_wiring::flat` –, so a change of the core is in the layer at the
  next build.
- `Client::open(shell, listener, views)` answers with the client and
  the app's constants; the views named start from the answer. `listener`
  (`StaleViews`) hears the stale views' kinds and, with
  `with_unhandled_told_to`, the errors no domain code handled – the CLI
  prints them, the harness fails a scenario on one. `start()` runs the
  start on the runtime's thread and returns at rest, `background()`
  writes on the caller's thread. A shell function is
  `ShellFns(|kind, args| shell_call(call_shell_fn(kind, args)))` on the
  caller's thread.
- An event is emitted as every shell emits it:
  `client.emit(&layer::<model>_event::<command>(…))` returns at once,
  numbered, its command called on a thread of the runtime's, and
  `.answered()` waits for its change. `client.process_event(…)` is
  `emit`, the answer, then the app at rest (`wait_until_at_rest`: the
  runtime's threads ended, everything the change asked for ran) – for the
  CLI and most scenarios; never a wait by the clock. `stamp` (numbered,
  nothing run) and `process(received)` (the command and its outcome on
  the caller's thread) are the tests' only, for a scenario that places
  two events' processing by hand – behind the feature `test_support`,
  which only the harness enables. A view
  `client.view(ViewKind::<View>.value(), &args, <View>::from_bytes)`
  (pulled with the digest of the bytes held), a query
  `client.query(&bytes, …)`. An error is read from its bytes:
  `CoreError::Refused { error, phrase }` for a refusal the user can
  answer (`phrase.text(language)`), `Failed { error, message }` for any
  other – `message`, the core's text, is what its `Display` prints.
- A start that failed is `StartFailed` (`StartFailed::of_open` for a
  Rust shell's own load, `from_answer` for a failed open's bytes): its
  `help()` – the core's rule over `ShellFns` –, the instruction's phrase
  (`instruction_phrase`), the error line; the CLI prints the phrase and
  the line, the line alone where the rule could not be asked. `tests/start_failed.rs` opens a damaged state on SQLite,
  sets it aside and opens again.
- They name no model, command, view or error type of the core: the
  layer's types, `app_wiring::runtime` and the capabilities' struct
  only. A test that needs a model's internals is a unit test in
  `app_core`.
