# LLM_PROJECT.md — MyApp

What the general rules leave to the project
(`LLM_GENERAL/LLM_PROJECT_TEMPLATE.md` names these headings). A row or
line that names a crate or a shell applies once that part exists.

## Stacks

`rust`, `swift`, `kotlin`, `flutter`, `apple`, `nix_just`.

## Gate triggers

- a domain type or a model of `app_core`;
- a model's persistence shape, a migration;
- the bridge surface (`app_wiring/myapp_shell_bridge`, the schema the
  shells' typed layers read);
- anything in the Amboss repository (the generator, the runtime, a
  capability);
- a file format or a format two devices exchange.

## Edge cases

- platform constraints: what iOS and Android allow in the background,
  what the simulator and the emulator cannot do;
- data safety and consent: what must never be lost, what leaves the
  device;
- the generator's limits: every model fits a storage shape Amboss
  supports;
- async invariants: a flow over several events persists its
  intermediate state, other commands may run in between.

## Spec checks

- every new or changed persisted type fits a storage shape of Amboss's
  generator;
- no crate of `app_core` reads the clock, performs IO or depends on a
  shell.

## Commit scopes

The first segment names the feature; add each here when its first
commit is made. Standing scopes: `tooling`, `shells`, `plan`, `llm`,
`readme`. Features: `app_model` (the app's own model and the start),
`rust-shells` (the CLI and the integration tests on bytes).
<!-- >>> shell:swift_ui,kotlin -->
`native-shells` (the iOS, Mac and Android shells on the shell bridge).
<!-- <<< shell:swift_ui,kotlin -->
<!-- >>> shell:flutter -->
`flutter-shell` (the Flutter shell through dart:ffi).
<!-- <<< shell:flutter -->
<!-- >>> sample -->
`sample` — the sample app (the todo list); gone with it.
<!-- <<< sample -->

- `chore(tooling): the Android SDK at the pinned revision`
- `docs(plan): the first feature's gap report`

## Generated files

| File                                                   | Regenerate with      |
|--------------------------------------------------------|----------------------|
| `target/schema/app.fbs` (the schema every shell's typed layer is written from) | `cargo xtask schema` (in the recipes below) |
| `assets/icon/for_web/` (the app icon as flat SVGs for the web, one per appearance) | `cargo xtask render-icon`, from `assets/icon/app_icon.svg` – change the SVG, never the output |
| `shells/shell_swift_ui/MyApp/AppIcon.icon` (the app icon, its layers per appearance), `MyApp/Assets.xcassets`'s `LaunchBackground` and `LaunchMark` (the launch screen, named by `Support/Info.plist`'s `UILaunchScreen`) | `cargo xtask render-icon`, from `assets/icon/app_icon.svg` and `splash.svg` <!-- shell:swift_ui --> |
| `shells/shell_kotlin/app/src/main/res/values/splash_colors.xml`, `res/drawable/splash_mark.xml` (the launch screen; the theme `Theme.App.Starting` in `res/values/themes.xml`) | `cargo xtask render-icon`, from `assets/icon/splash.svg` <!-- shell:kotlin --> |
| `target/bridge/apple/**` (the xcframework, the schema's Swift typed layer and flatc's code, the string catalog, `CorePhrase+Text.swift` and `ShellPhrase.swift`, the link to Amboss's `AmbossShell` package, `Version.xcconfig`: `Cargo.toml`'s version as `MARKETING_VERSION`, which `shells/MinimumOS.xcconfig` includes – the Xcode project sets none of its own) | `just xcframework`; `Version.xcconfig` also every recipe that builds the app <!-- shell:swift_ui --> |
| `target/bridge/android/**` (the library, the schema's Kotlin typed layer – it reads the bytes itself, no flatc –, the string resources, `PhraseText.kt` and `ShellPhrase.kt`) | `just android` <!-- shell:kotlin --> |
| `shells/shell_flutter/lib/schema/` (the schema's Dart typed layer and flatc's readers), `lib/i18n_generated/` (the `.arb` files, `phrase_text.dart`, gen-l10n's `AppLocalizations`) | `just flutter-gen`; the bridge's library is built by the package's build hook (`hook/build.dart`) at each `flutter test` / `flutter build` <!-- shell:flutter --> |
| `layer.rs`, `core_phrase.rs` in the `OUT_DIR` of `rust_shell_client` (the Rust shells' typed layer) | a build; a fix goes into the generator |
| what Amboss's macros expand to                         | a build; a fix goes into the generator |

## Fresh workspace

<!-- >>> shell:swift_ui -->
- `just xcframework` before the first Xcode build (or before opening the
  project): the xcframework, the generated Swift and the link Xcode
  resolves Amboss's `AmbossShell` package through are under
  `target/bridge/apple/` and absent until then.
<!-- <<< shell:swift_ui -->
<!-- >>> shell:kotlin -->
- `just android` before the first Gradle build; copy the ignored
  `shells/shell_kotlin/local.properties` and `keystore.properties` from
  the default workspace.
<!-- <<< shell:kotlin -->
<!-- >>> shell:flutter -->
- `just flutter-gen` before the first `dart format`, `dart analyze` or
  Flutter build: the typed layer, the texts and the package config are
  absent until then.
<!-- <<< shell:flutter -->
- Every build output is under the workspace's own `target/`; the first
  build is cold.

## Verify

| Touched                                  | Command                                                                 |
|------------------------------------------|-------------------------------------------------------------------------|
| one crate                                | `cargo test -p <crate>`                                                 |
| Amboss (its repository)                  | there: `cargo test --workspace`; here: with the `path` lines of `Cargo.toml` in use, rebuild the dependants; with the `git` lines, once the change is on GitHub, `cargo update -p amboss_core` first |
| cross-model or runtime behaviour         | `cargo test -p shell_integration_tests`                                 |
| any Rust                                 | `cargo clippy --workspace --all-targets -- -D warnings`                 |
| the bridge surface                       | `cargo test -p myapp_shell_bridge`, then each shell's row              |
| `shells/shell_swift_ui/`                 | `env -u MACOSX_DEPLOYMENT_TARGET xcodebuild -project shells/shell_swift_ui/MyApp.xcodeproj -scheme MyApp -destination "platform=iOS Simulator,id=$(just _simulator)" -derivedDataPath target/xcode build` (`test` in place of `build`: the client's and the screen's tests over a fake transport, the screen's against the real core, the launch test) <!-- shell:swift_ui --> |
| `shells/shell_kotlin/`                   | `just android`, then in `shells/shell_kotlin`: `./gradlew :app:testDebugUnitTest assembleDebug` <!-- shell:kotlin --> |
| `shells/shell_flutter/`                  | `just flutter-test` (the bridge's tests and clippy, `dart analyze --fatal-infos`, `flutter test`: the client, the screens, the native tests on the real core); `just flutter-test-ios` (the integration tests on the simulator) <!-- shell:flutter --> |
| final commit                             | `cargo test --workspace`, the clippy line, each shell's row |

In a workspace, the shells' steps run from the default directory:
`just ws <step> <workspace>` (the steps: the `ws` recipe).

Format what you touched:
- Rust: `cargo fmt -p <crate>`
<!-- >>> shell:swift_ui -->
- Swift: `swift format --in-place <touched files>`
<!-- <<< shell:swift_ui -->
<!-- >>> shell:flutter -->
- Dart: `dart format <touched files>`
<!-- <<< shell:flutter -->

Never:
- `just lint`, `cargo fmt --all` (it follows the path dependencies into
  the Amboss checkout)
<!-- >>> shell:swift_ui -->
- `swift format --recursive .`
<!-- <<< shell:swift_ui -->

## UI theme

- `app_core/presentation/src/constants.rs` — the app's constants, which
  every shell takes from the core (the screen's spacing, the refusal
  colour, the scheme's seed), handed with the open's answer: the core's
  part of each shell's theme, read from the client (`client.theme`).
<!-- >>> shell:swift_ui -->
- `shells/shell_swift_ui/MyApp/Theme.swift` — `Theme.Spacing`, `.Size`,
  `.Radius`, `.Text`, `.Colors`.
<!-- <<< shell:swift_ui -->
<!-- >>> shell:kotlin -->
- `shells/shell_kotlin/app/src/main/java/app/myapp/ui/Theme.kt` —
  `Spacing`, `Sizes`, `Texts`, `Colors`, `MyAppTheme`.
<!-- <<< shell:kotlin -->
<!-- >>> shell:flutter -->
- `shells/shell_flutter/lib/ui/theme.dart` — `Spacing`, `Sizes`, `Texts`,
  `AppColors` (Flutter's material library has a `Colors`), `myAppTheme`.
<!-- <<< shell:flutter -->

A token is added to each shell's file under the same name, snapped to the
scales of `LLM_GENERAL/UI_DESIGN_PRINCIPLES.md`, with a one-line doc of
its use; an existing one is reused first. A token only one platform
needs (its framework draws the other's itself) stays in its file and
says so in its doc. A token every shell takes alike is a field of the
core's constants instead, kept by no shell. The touch minimum differs by
platform (44 pt, 48 dp). A screen names no colour, font or size of its
own: a framework control keeps its own typography. Status pairs: none
yet; the core's refusal colour stands on the screen's background.

## Gotchas

- This machine's `sed` is BSD's: `sed -i` wants a suffix argument and
  `\n` means nothing in a replacement. Edit with `perl -pi -e` (or
  `perl -0pi -e` across lines).
- `app_core`, `app_wiring/i18n` and the bridge deny `unwrap`, `expect`,
  `panic!` and indexing outside tests (`#![cfg_attr(not(test), deny(…))]`).
<!-- >>> shell:kotlin -->
- A view's bytes reach Kotlin as a read-only direct buffer over the
  runtime's memory, given back once the buffer is unreachable; on
  Android a slice or a duplicate of it does not keep it reachable. The
  client copies it by the handed buffer itself (`CoreClient`'s
  `copied()`) and the typed layer reads the copy eagerly: nothing of the
  buffer is kept.
<!-- <<< shell:kotlin -->
<!-- >>> shell:swift_ui -->
- Xcode resolves Amboss's Swift package through the link
  `target/bridge/apple/AmbossShell`, which `just xcframework` points at
  wherever cargo has `amboss_shell_ffi`.
- The first `xcodebuild … test` clones the simulator per test target:
  minutes before the first test line.
<!-- <<< shell:swift_ui -->
