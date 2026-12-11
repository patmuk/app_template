# LLM_REFERENCES.md — MyApp

Curated external docs for LLM-assisted work. Consult via `WebFetch`
when working in the relevant area preferably.

Subdirectories may have own `LLM_REFERENCES.md` — always read the closest to the code you are touching.

## Per-area references

### Rust core (`app_core/`, sub-crates, `app_wiring/`)
- The Rust Reference / std: https://doc.rust-lang.org/std/
- thiserror (error enums): https://docs.rs/thiserror/
- serde (derive, `#[serde(default)]`): https://serde.rs/
- rusqlite: https://docs.rs/rusqlite/
- refinery (embedded migrations, checksums): https://docs.rs/refinery/
- parking_lot (the model locks): https://docs.rs/parking_lot/
- log (the domain's traces): https://docs.rs/log/
- Clippy lints (`unwrap_used`, `indexing_slicing`, …): https://rust-lang.github.io/rust-clippy/master/

### Translations (`app_wiring/i18n/`)
- Fluent syntax (the `.ftl` files; `i18n_catalog` reads a subset): https://projectfluent.org/fluent/guide/
- fluent-syntax (the parser, its AST): https://docs.rs/fluent-syntax/
- intl_pluralrules (a number's CLDR plural category): https://docs.rs/intl_pluralrules/
- CLDR plural rules per language: https://www.unicode.org/cldr/charts/latest/supplemental/language_plural_rules.html
<!-- >>> shell:swift_ui -->
- String catalogs (`.xcstrings`, what `cargo xtask i18n --apple` writes): https://developer.apple.com/documentation/xcode/localizing-and-varying-text-with-a-string-catalog
<!-- <<< shell:swift_ui -->
<!-- >>> shell:kotlin -->
- Android string resources (escapes, `<plurals>`, locale folders): https://developer.android.com/guide/topics/resources/string-resource
- Android per-app language (`localeConfig`): https://developer.android.com/guide/topics/resources/app-languages
<!-- <<< shell:kotlin -->

### The bridge (`app_wiring/myapp_shell_bridge/`)
- Amboss's native transport (the C ABI, the JNI entries, the Swift package, the Kotlin library): the Amboss repository, `runtime/shell_ffi/README.md`
- FlatBuffers (the schema language, flatc, the runtimes the typed layers stand on): https://flatbuffers.dev/
<!-- >>> shell:swift_ui -->
- `xcodebuild -create-xcframework`: `xcodebuild -create-xcframework -help`
- Rust on Apple targets (`aarch64-apple-ios-macabi`): https://doc.rust-lang.org/rustc/platform-support/apple-ios-macabi.html
<!-- <<< shell:swift_ui -->

<!-- >>> shell:swift_ui -->
### Swift UI (`shells/shell_swift_ui/MyApp/`)
- The Swift Programming Language: https://docs.swift.org/swift-book/documentation/the-swift-programming-language/
- Swift API Design Guidelines (naming, argument labels): https://www.swift.org/documentation/api-design-guidelines/
- Swift 6 concurrency migration guide (data-race safety, `Sendable`, actors): https://www.swift.org/migration/documentation/migrationguide/
- Swift Evolution proposals (exact semantics of a language feature): https://www.swift.org/swift-evolution/
- SwiftUI: https://developer.apple.com/documentation/swiftui
- Observation (`@Observable`): https://developer.apple.com/documentation/observation
- Human Interface Guidelines: https://developer.apple.com/design/human-interface-guidelines
<!-- <<< shell:swift_ui -->

<!-- >>> shell:kotlin -->
### Kotlin bridge and Compose UI (`shells/shell_kotlin/`)
- Kotlin language reference: https://kotlinlang.org/docs/home.html
- Kotlin coroutines (`Flow`, `StateFlow`): https://kotlinlang.org/docs/coroutines-guide.html
- Jetpack Compose: https://developer.android.com/develop/ui/compose/documentation
- Material 3 for Compose: https://developer.android.com/develop/ui/compose/designsystems/material3
- Gradle Kotlin DSL: https://docs.gradle.org/current/userguide/kotlin_dsl.html
- Android Gradle plugin (build variants, signing): https://developer.android.com/build
- Rust on Android targets (the NDK linker): https://doc.rust-lang.org/rustc/platform-support/android.html
<!-- <<< shell:kotlin -->

<!-- >>> shell:flutter -->
### Flutter UI (`shells/shell_flutter/`)
- Dart language: https://dart.dev/language
- `dart:ffi`: https://dart.dev/interop/c-interop
- Build hooks (native assets): https://dart.dev/tools/hooks
- Flutter: https://docs.flutter.dev/
- Material 3 for Flutter: https://docs.flutter.dev/ui/design/material
- Texts (gen-l10n, `.arb`): https://docs.flutter.dev/ui/internationalization
- Widget tests: https://docs.flutter.dev/cookbook/testing/widget/introduction
- Integration tests: https://docs.flutter.dev/testing/integration-tests
<!-- <<< shell:flutter -->

### Tests
<!-- >>> shell:swift_ui -->
- Swift Testing: https://developer.apple.com/documentation/testing
- XCTest (UI and performance tests only): https://developer.apple.com/documentation/xctest
<!-- <<< shell:swift_ui -->
- `cargo test` (filters, `--no-fail-fast`, `-- --ignored`): https://doc.rust-lang.org/cargo/commands/cargo-test.html

## Repository-wide references

- Cargo workspaces, `[workspace.dependencies]`: https://doc.rust-lang.org/cargo/reference/workspaces.html
- fenix (the nix Rust toolchain, `fromToolchainFile`): https://github.com/nix-community/fenix
<!-- >>> shell:kotlin,flutter -->
- android-nixpkgs (the Android SDK / NDK): https://github.com/tadfisher/android-nixpkgs
<!-- <<< shell:kotlin,flutter -->
<!-- >>> shell:swift_ui,flutter -->
- xcodes (installs the pinned Xcode): https://github.com/XcodesOrg/xcodes
<!-- <<< shell:swift_ui,flutter -->
<!-- >>> shell:swift_ui -->
- swift-format (configuration, rules): https://github.com/swiftlang/swift-format
- DocC (doc comment syntax): https://www.swift.org/documentation/docc/
<!-- <<< shell:swift_ui -->
<!-- >>> shell:swift_ui,flutter -->
- Xcode: https://developer.apple.com/documentation/xcode
- `xcrun simctl` (install / launch / screenshot on simulators): `xcrun simctl help`
- `xcrun devicectl` (install / launch on devices): `xcrun devicectl help`
- libimobiledevice (`idevicesyslog`, `idevice_id`): https://libimobiledevice.org/
<!-- <<< shell:swift_ui,flutter -->
- jj: https://jj-vcs.github.io/jj/latest/
- just: https://just.systems/man/en/
