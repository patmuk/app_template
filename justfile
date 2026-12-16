# The recipes name the crates and the shells' projects of README.md's layout
# before they exist; each works once its part is there.

# Strict bash for all recipes

set shell := ["bash", "-eu", "-o", "pipefail", "-c"]

# Allow .env to override BUNDLE_ID / SIMULATOR_NAME, etc.

set dotenv-load := true

# -------------------------------------------------------------------
# Config
# -------------------------------------------------------------------
# The app's bundle id (or set BUNDLE_ID in .env)

BUNDLE_ID := env('BUNDLE_ID', 'app.myapp')

# >>> shell:swift_ui,flutter
# The app's minimum iOS: from the environment (the dev shell exports it), else
# straight from the xcconfig Xcode reads; no default, a recipe that needs it
# fails without one. Override for one build with
# IPHONEOS_DEPLOYMENT_TARGET=27.1 just …

IPHONEOS_DEPLOYMENT_TARGET_ENV := env('IPHONEOS_DEPLOYMENT_TARGET', shell("sed -n 's/^IPHONEOS_DEPLOYMENT_TARGET = //p' shells/MinimumOS.xcconfig"))

# The simulator the recipes run on, by name (`xcrun simctl list devices
# available`); unset, the first available iPhone (`_simulator`).

SIMULATOR_NAME := env('SIMULATOR_NAME', '')
# <<< shell:swift_ui,flutter
# >>> shell:swift_ui
XCODEPROJ := 'shells/shell_swift_ui/MyApp.xcodeproj'
SCHEME := 'MyApp'
DERIVED_DATA := 'target/xcode'

# Xcode builds without nixpkgs' MACOSX_DEPLOYMENT_TARGET: beside the dev
# shell's IPHONEOS_DEPLOYMENT_TARGET it fails the build of a package product
# (FlatBuffers'), whose tapi step names no target ("conflicting deployment
# targets").

XCODEBUILD := 'env -u MACOSX_DEPLOYMENT_TARGET xcodebuild'
# <<< shell:swift_ui

# The runtime's SQLite file (app_wiring's RuntimeConfig); keep in step.

DB_NAME := env('DB_NAME', 'myapp.db')

# The bridge crate – every shell's library, Amboss's byte transport over the
# runtime – and where its products go: every build output lives under target/,
# so `cargo clean` removes them all. The shells' projects reference
# target/bridge/* by relative path.

BRIDGE_CRATE := 'myapp_shell_bridge'
# >>> shell:kotlin
BRIDGE_SO := 'libmyapp_shell_bridge.so'
ANDROID_JNI := 'target/bridge/android/jniLibs/arm64-v8a'
ANDROID_BRIDGE := 'target/bridge/android'
KOTLIN_GENERATED := 'target/bridge/android/generated'
# <<< shell:kotlin
# >>> shell:swift_ui
BRIDGE_LIB := 'libmyapp_shell_bridge.a'
CORE_DIR := 'target/bridge/apple'
XCFRAMEWORK := CORE_DIR + '/MyAppCore.xcframework'
# Touched by every xcframework build.
XCFRAMEWORK_STAMP := CORE_DIR + '/.xcframework-built'
GENERATED := CORE_DIR + '/generated'
# Amboss's Swift package (the transport, PulledView), linked here from
# wherever cargo has amboss_shell_ffi; the Xcode project references it at
# this path.
AMBOSS_SHELL_PACKAGE := CORE_DIR + '/AmbossShell'
# The app's version for Xcode, written from Cargo.toml (`_version-xcconfig`);
# shells/MinimumOS.xcconfig includes it.
VERSION_XCCONFIG := CORE_DIR + '/Version.xcconfig'
# <<< shell:swift_ui

# -------------------------------------------------------------------
# Default
# -------------------------------------------------------------------

default: help

help:
    @echo ""
    @echo "Available recipes:"
    @just --list
    @echo ""
    @echo "Examples:"
    @echo "  just test"
    @echo "  just run-ios" # shell:swift_ui
    @echo "  just run-device" # shell:swift_ui
    @echo "  just run-mac" # shell:swift_ui
    @echo "  just release" # shell:swift_ui
    @echo "  just cli"

# >>> init
# -------------------------------------------------------------------
# The template: gone from the justfile once `just init` ran
# -------------------------------------------------------------------

# Turn this copy of the template into your app: asks its name, its bundle id, where Amboss and the rules are, its licence (flags: xtask/init.sh)
[positional-arguments]
init *ARGS:
    bash xtask/init.sh "$@"

# The template's own test: what a copy holds, and what `init` makes of it
test-init:
    bash xtask/tests/init_test.sh
# <<< init

# >>> sample
# Remove the sample app (the todo list) and keep the general wiring; removes itself too (xtask/remove_sample.sh)
remove-sample:
    bash xtask/remove_sample.sh
# <<< sample

# >>> remove-shell
# Remove a shell (swift_ui, kotlin or flutter) with all that only it needs: its recipes, its docs, its toolchain (xtask/remove_shell.sh)
remove-shell SHELL:
    bash xtask/remove_shell.sh "{{ SHELL }}"
# <<< remove-shell

# -------------------------------------------------------------------
# Test, lint
# -------------------------------------------------------------------

# Every crate's tests (per crate: cargo test -p <crate>)
test:
    cargo test --workspace

# A step in a jj workspace of this repository, inside the dev shell – the one
# way to run the dev shell for a workspace: the flake is evaluated here, in the
# git-backed directory, and the step runs in the workspace (a flake in a
# directory without `.git` copies the whole tree into the nix store). Only the
# steps below, only in this repository's workspaces, and the recipes named are
# this justfile's, not the workspace's – so agents may run it without asking
# (`Bash(just ws:*)`).
# Steps: test, verify-shells (each shell's tests), and per shell
#   xcframework, swift-test # shell:swift_ui
#   android, kotlin-test, apk # shell:kotlin
#   flutter-gen, flutter, flutter-test, flutter-test-ios # shell:flutter
# Example: just ws verify-shells ../app_template-my-task
ws STEP WORKSPACE:
    #!/usr/bin/env bash
    set -euo pipefail
    here="$(pwd -P)"
    if [ ! -d "$here/.git" ]; then
        echo "just ws runs from the git-backed default directory only, not from a workspace" >&2
        exit 2
    fi
    ws="$(cd "{{ WORKSPACE }}" && pwd -P)"
    repo="$(cd "$ws/.jj" 2>/dev/null && cd "$(cat repo 2>/dev/null)" 2>/dev/null && pwd -P || true)"
    if [ "$ws" = "$here" ] || [ "$repo" != "$here/.jj/repo" ]; then
        echo "not a jj workspace of this repository: $ws" >&2
        exit 2
    fi
    q_ws="$(printf %q "$ws")"
    recipe() { echo "just --justfile $(printf %q "$here/justfile") --working-directory $q_ws $1"; }
    # >>> shell:swift_ui
    swift_test="$(recipe xcframework) && cd $q_ws && udid=\"\$($(recipe _simulator))\" && {{ XCODEBUILD }} -project {{ XCODEPROJ }} -scheme {{ SCHEME }} -destination \"platform=iOS Simulator,id=\$udid\" -derivedDataPath {{ DERIVED_DATA }} CODE_SIGNING_ALLOWED=NO test"
    # <<< shell:swift_ui
    # >>> shell:kotlin
    kotlin_test="$(recipe android) && cd $q_ws/shells/shell_kotlin && ./gradlew testDebugUnitTest"
    # <<< shell:kotlin
    # >>> shell:flutter
    # The build hook (native_toolchain_rust) runs rustup's cargo, outside
    # the dev shell's PATH.
    flutter_path="export PATH=\"\$PATH:\$HOME/.cargo/bin\""
    # <<< shell:flutter
    case "{{ STEP }}" in
        test) cmd="$(recipe test)" ;;
        # >>> shell:swift_ui
        xcframework) cmd="$(recipe xcframework)" ;;
        swift-test) cmd="$swift_test" ;;
        # <<< shell:swift_ui
        # >>> shell:kotlin
        android | apk) cmd="$(recipe "{{ STEP }}")" ;;
        kotlin-test) cmd="$kotlin_test" ;;
        # <<< shell:kotlin
        # >>> shell:flutter
        flutter-gen | flutter | flutter-test | flutter-test-ios) cmd="$flutter_path && $(recipe "{{ STEP }}")" ;;
        # <<< shell:flutter
        verify-shells)
            cmd=":"
            cmd="$cmd && $swift_test" # shell:swift_ui
            cmd="$cmd && $kotlin_test" # shell:kotlin
            cmd="$cmd && $flutter_path && $(recipe flutter-test)" # shell:flutter
            ;;
        *) echo "unknown step {{ STEP }} – the steps: the comment above the recipe ws" >&2; exit 2 ;;
    esac
    exec nix develop --command bash -eu -o pipefail -c "$cmd"

# Not for a task's verify step, which formats touched files only
# (the general rules, LLM_GENERAL/LLM_WAYS_OF_WORKING.md §4).

# Format and lint EVERYTHING: cargo fmt, clippy -D warnings, the shells' formatters
lint:
    cargo fmt --all
    cargo clippy --workspace -- -D warnings
    swift format --in-place --recursive shells/shell_swift_ui/MyApp # shell:swift_ui

# >>> shell:swift_ui
# -------------------------------------------------------------------
# The Rust → Swift bridge (shell_swift_ui)
# -------------------------------------------------------------------

# Build the bridge for device, simulator and Catalyst, write the schema's Swift typed layer and the texts, assemble the xcframework
xcframework: _bridge-libs _swift-layer _i18n-apple _version-xcconfig _amboss-shell-package _assemble-xcframework
    @touch "{{ XCFRAMEWORK_STAMP }}"
    @echo "✅ {{ XCFRAMEWORK }} and {{ GENERATED }}/app.swift"

# Builds the xcframework when it is missing or older than any Rust source,
# manifest or lock it is made of, or than the minimum OS it is built for
# (the run recipes depend on it). The version is written either way.
_xcframework-fresh: _version-xcconfig
    #!/usr/bin/env bash
    set -euo pipefail
    stamp="{{ XCFRAMEWORK_STAMP }}"
    if [ -f "$stamp" ] && [ -d "{{ XCFRAMEWORK }}" ] && [ -f "{{ GENERATED }}/app.swift" ] \
        && [ -f "{{ AMBOSS_SHELL_PACKAGE }}/Package.swift" ] \
        && [ -z "$(find app_core app_wiring Cargo.toml Cargo.lock .cargo shells/MinimumOS.xcconfig \
            \( -name target -o -name build -o -name .gradle \) -prune -o \
            -newer "$stamp" \( -name '*.rs' -o -name '*.toml' -o -name '*.ftl' -o -name '*.xcconfig' -o -name Cargo.lock \) -print -quit 2>/dev/null)" ]; then
        exit 0
    fi
    echo "The core changed since the last xcframework - building it first."
    just xcframework

# One static library per Apple target (`cargo rustc --crate-type staticlib`:
# the crate names other kinds too). IPHONEOS_DEPLOYMENT_TARGET
# is read by rustc, cc and Amboss's Swift builds (amboss_ffi_apple_build)
# alike (flake.nix exports it).
_bridge-libs:
    for target in aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-ios-macabi; do \
        IPHONEOS_DEPLOYMENT_TARGET="{{ IPHONEOS_DEPLOYMENT_TARGET_ENV }}" \
        cargo rustc --release -p {{ BRIDGE_CRATE }} --lib --crate-type staticlib --target "$target"; \
    done

# The schema's Swift typed layer (`app.swift`) and flatc's code beside it
# (`app_generated.swift`): one module, the Xcode project's MyAppCore target.
# The folder is written afresh, so nothing of an older layer stays.
_swift-layer:
    rm -rf {{ GENERATED }}
    mkdir -p {{ GENERATED }}
    cargo run -p xtask -- schema --swift {{ GENERATED }}
    flatc --swift -o {{ GENERATED }} target/schema/app.fbs

# The translations (app_wiring/i18n/locales) as the app's string catalog and
# the Swift that words the layer's `CorePhrase` with it and holds the shells'
# texts as `ShellPhrase`, beside the layer.
_i18n-apple:
    cargo run -p xtask -- i18n --apple {{ GENERATED }}

# The app's version, `[workspace.package] version` of Cargo.toml – the one
# place it is written –, as Xcode's MARKETING_VERSION: every target's, through
# the project's base configuration (MinimumOS.xcconfig includes this file).
# Gradle reads Cargo.toml itself. Written only when it changed, so Xcode sees
# no new configuration at every run.
_version-xcconfig:
    #!/usr/bin/env bash
    set -euo pipefail
    version="$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml)"
    if [ -z "$version" ]; then
        echo "no version in Cargo.toml's [workspace.package]" >&2
        exit 1
    fi
    line="MARKETING_VERSION = $version"
    mkdir -p "{{ CORE_DIR }}"
    if [ "$(cat "{{ VERSION_XCCONFIG }}" 2>/dev/null)" != "$line" ]; then
        printf '%s\n' "$line" >"{{ VERSION_XCCONFIG }}"
    fi

# Amboss's Swift package, where cargo has amboss_shell_ffi (the sibling Amboss
# checkout the root Cargo.toml links by path, or cargo's git checkout), linked
# at AMBOSS_SHELL_PACKAGE.
_amboss-shell-package:
    #!/usr/bin/env bash
    set -euo pipefail
    manifest="$(cargo metadata --format-version 1 | /usr/bin/python3 -c 'import json, sys; print(next(p["manifest_path"] for p in json.load(sys.stdin)["packages"] if p["name"] == "amboss_shell_ffi"))')"
    mkdir -p "{{ CORE_DIR }}"
    ln -sfn "$(dirname "$manifest")/swift" "{{ AMBOSS_SHELL_PACKAGE }}"

# `xcodebuild -create-xcframework` wants one headers directory per library:
# the C ABI's header, Amboss's `amboss_shell.h`, without a module map – the
# Swift package's `AmbossShellFFI` is its module. It refuses to overwrite, so
# the old framework goes first. The Catalyst slice is the
# `aarch64-apple-ios-macabi` library.
_assemble-xcframework:
    headers="{{ CORE_DIR }}/headers"; \
    rm -rf "$headers" "{{ XCFRAMEWORK }}"; \
    mkdir -p "$headers"; \
    cp "{{ AMBOSS_SHELL_PACKAGE }}/Sources/AmbossShellFFI/include/amboss_shell.h" "$headers/"; \
    xcodebuild -create-xcframework \
        -library target/aarch64-apple-ios/release/{{ BRIDGE_LIB }} -headers "$headers" \
        -library target/aarch64-apple-ios-sim/release/{{ BRIDGE_LIB }} -headers "$headers" \
        -library target/aarch64-apple-ios-macabi/release/{{ BRIDGE_LIB }} -headers "$headers" \
        -output "{{ XCFRAMEWORK }}"
# <<< shell:swift_ui

# >>> shell:kotlin
# -------------------------------------------------------------------
# The Rust → Kotlin bridge (shell_kotlin)
# -------------------------------------------------------------------

# Build the bridge for Android (arm64: phones and the Apple Silicon emulator), write the schema's Kotlin typed layer and the texts
android: _android-libs _kotlin-layer _i18n-android
    @echo "✅ {{ ANDROID_JNI }}/{{ BRIDGE_SO }} and {{ KOTLIN_GENERATED }}"

# The bridge as a shared library with the JNI entries (`--features android`;
# `cargo rustc --crate-type cdylib`, so no static library is linked for
# Android). The NDK's clang links it and compiles the C the crates carry
# (SQLite); flake.nix exports the NDK.
_android-libs:
    #!/usr/bin/env bash
    set -euo pipefail
    : "${ANDROID_NDK_ROOT:?run inside the dev shell (nix develop)}"
    bin="$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/darwin-x86_64/bin"
    api="${ANDROID_MIN_SDK:-24}"
    export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$bin/aarch64-linux-android$api-clang"
    export CC_aarch64_linux_android="$bin/aarch64-linux-android$api-clang"
    export AR_aarch64_linux_android="$bin/llvm-ar"
    cargo rustc --release -p {{ BRIDGE_CRATE }} --features android --lib --crate-type cdylib --target aarch64-linux-android
    mkdir -p "{{ ANDROID_JNI }}"
    cp "${CARGO_TARGET_DIR:-target}/aarch64-linux-android/release/{{ BRIDGE_SO }}" "{{ ANDROID_JNI }}/"

# The schema's Kotlin typed layer (package app.myapp.schema), which reads the
# bytes itself: no flatc. The folder is written afresh, so nothing of an older
# layer stays.
_kotlin-layer:
    rm -rf {{ KOTLIN_GENERATED }}
    mkdir -p {{ KOTLIN_GENERATED }}
    cargo run -p xtask -- schema --kotlin {{ KOTLIN_GENERATED }}

# The translations as Android string resources and the Kotlin that words the
# layer's `CorePhrase` with them and holds the shells' texts as `ShellPhrase`
# (Gradle takes both from target/bridge/android).
_i18n-android:
    cargo run -p xtask -- i18n --android {{ ANDROID_BRIDGE }}

# Build the debug APK (after `just android`)
apk:
    cd shells/shell_kotlin && ./gradlew assembleDebug

# Google Play's bundle is signed with the upload key when
# shells/shell_kotlin/keystore.properties names one (unsigned otherwise). Its versionCode is the build number of xtask/build_number.sh,
# as the App Store's archives' (`just release`).

# Build the release bundle for Google Play (after `just android`)
aab: android
    #!/usr/bin/env bash
    set -euo pipefail
    export BUILD_NUMBER="$(xtask/build_number.sh)"
    echo "Build number $BUILD_NUMBER"
    cd shells/shell_kotlin && ./gradlew bundleRelease

# Install and launch the debug APK on the running emulator or the attached phone
run-android: android apk
    adb install -r target/gradle/app/outputs/apk/debug/app-debug.apk
    adb shell am start -n {{ BUNDLE_ID }}/.MainActivity
# <<< shell:kotlin

# >>> shell:flutter
# -------------------------------------------------------------------
# The Flutter shell (shells/shell_flutter)
# -------------------------------------------------------------------

FLUTTER_DIR := 'shells/shell_flutter'

# The Flutter shell's generated code: the schema's Dart typed layer and flatc's readers under it, the texts (.arb files, phrase_text.dart), the packages
flutter-gen:
    cargo run -p xtask -- schema --flutter {{ FLUTTER_DIR }}/lib/schema
    flatc --dart -o {{ FLUTTER_DIR }}/lib/schema target/schema/app.fbs
    cargo run -p xtask -- i18n --flutter {{ FLUTTER_DIR }}/lib/i18n_generated
    cd {{ FLUTTER_DIR }} && flutter pub get

# Build the Flutter shell for the simulator and Android (the bridge through its hook)
flutter: flutter-gen
    cd {{ FLUTTER_DIR }} && flutter build ios --simulator --debug
    cd {{ FLUTTER_DIR }} && flutter build apk --debug

# The Flutter shell's tests: the bridge's (cargo, clippy; with the fixtures the Dart tests read) and the client's (the analyzer, flutter test)
flutter-test: flutter-gen
    cargo test -p {{ BRIDGE_CRATE }}
    cargo clippy -p {{ BRIDGE_CRATE }} --all-targets -- -D warnings
    cd {{ FLUTTER_DIR }} && dart analyze --fatal-infos
    cd {{ FLUTTER_DIR }} && flutter test

# The Flutter shell's integration tests on the simulator (SIMULATOR_NAME, else the first available iPhone)
flutter-test-ios: flutter-gen
    udid="$("{{ just_executable() }}" --justfile "{{ justfile() }}" _simulator)"; \
    cd {{ FLUTTER_DIR }} && flutter test integration_test -d "$udid"
# <<< shell:flutter

# >>> shell:swift_ui
# -------------------------------------------------------------------
# Run
# -------------------------------------------------------------------

# Extra args are launch arguments (DEBUG builds):
#   just run-ios -- <launch arguments>

# Build the app, install and launch it on the simulator
run-ios *ARGS: _xcframework-fresh
    #!/usr/bin/env bash
    set -euo pipefail
    udid="$("{{ just_executable() }}" --justfile "{{ justfile() }}" _simulator)"
    {{ XCODEBUILD }} -project "{{ XCODEPROJ }}" -scheme "{{ SCHEME }}" \
        -destination "platform=iOS Simulator,id=$udid" \
        -derivedDataPath "{{ DERIVED_DATA }}" CODE_SIGNING_ALLOWED=NO build
    open -a Simulator
    app="$(find "{{ DERIVED_DATA }}/Build/Products" -maxdepth 2 -name '{{ SCHEME }}.app' -path '*iphonesimulator*' | head -n1)"
    xcrun simctl install "$udid" "$app"
    # --terminate-running-process: a plain relaunch can race the old instance
    # and ignore the arguments.
    xcrun simctl launch --terminate-running-process "$udid" "{{ BUNDLE_ID }}" {{ ARGS }}

# Extra args are launch arguments, as for run-ios:
#   just run-device
# DEVICE picks a phone by name or UDID (`xcrun devicectl list devices`);
# without it, the first connected physical iPhone. Signing is automatic
# (the project's team); the phone must be unlocked, in Developer Mode, and
# trust this Mac. A stale xcframework is rebuilt first.

# Build the app, install and launch it on a USB-connected iPhone
run-device *ARGS: _xcframework-fresh
    #!/usr/bin/env bash
    set -euo pipefail
    list="$(mktemp)"
    xcrun devicectl list devices --json-output "$list" >/dev/null
    udid="$(/usr/bin/python3 - "$list" "${DEVICE:-}" <<'PY'
    import json, sys
    devices = json.load(open(sys.argv[1]))["result"]["devices"]
    wanted = sys.argv[2]
    def physical_iphone(d):
        hw = d.get("hardwareProperties", {})
        return hw.get("reality") == "physical" and hw.get("deviceType") == "iPhone"
    def wired(d):
        # The CoreDevice tunnel is built lazily, so a wired phone that nobody
        # talked to yet reports tunnelState "disconnected".
        return d.get("connectionProperties", {}).get("transportType") == "wired"
    for d in devices:
        hw = d.get("hardwareProperties", {})
        name = d.get("deviceProperties", {}).get("name", "")
        if wanted:
            if wanted in (name, hw.get("udid", "")):
                print(hw.get("udid", "")); break
        elif physical_iphone(d) and wired(d):
            print(hw.get("udid", "")); break
    PY
    )"
    rm -f "$list"
    if [ -z "$udid" ]; then
        echo "No connected iPhone${DEVICE:+ named '$DEVICE'}. Connect it by USB, unlock it, or set DEVICE." >&2
        exit 1
    fi
    echo "Installing on $udid"
    {{ XCODEBUILD }} -project "{{ XCODEPROJ }}" -scheme "{{ SCHEME }}" \
        -destination "id=$udid" -derivedDataPath "{{ DERIVED_DATA }}" \
        -allowProvisioningUpdates build
    app="$(find "{{ DERIVED_DATA }}/Build/Products" -maxdepth 2 -name '{{ SCHEME }}.app' -path '*-iphoneos*' | head -n1)"
    xcrun devicectl device install app --device "$udid" "$app"
    # A locked phone refuses the launch; the app is installed all the same.
    xcrun devicectl device process launch --terminate-existing --device "$udid" "{{ BUNDLE_ID }}" {{ ARGS }} \
        || echo "Installed. The launch failed - unlock the phone and open MyApp." >&2

# Extra args are launch arguments, as for run-ios:
#   just run-mac
# Signing is automatic (the project's team). A stale xcframework is
# rebuilt first.

# Build the Mac app (Catalyst) and launch it on this Mac
run-mac *ARGS: _xcframework-fresh
    #!/usr/bin/env bash
    set -euo pipefail
    {{ XCODEBUILD }} -project "{{ XCODEPROJ }}" -scheme "{{ SCHEME }}" \
        -destination 'platform=macOS,variant=Mac Catalyst' \
        -derivedDataPath "{{ DERIVED_DATA }}" -allowProvisioningUpdates build
    app="$(cd "{{ DERIVED_DATA }}/Build/Products/Debug-maccatalyst" && pwd)/{{ SCHEME }}.app"
    # The simulator's app is a process named alike on this Mac: only the
    # instance of this build goes. A relaunch beside it would be handed to
    # the old instance, without the arguments.
    binary="$app/Contents/MacOS/{{ SCHEME }}"
    pkill -f "^$binary" || true
    while pgrep -f "^$binary" >/dev/null; do sleep 0.2; done
    # `open` hands everything after --args to the app, just's own `--` too.
    set -- {{ ARGS }}
    if [ "${1:-}" = "--" ]; then shift; fi
    open "$app" --args "$@"
# <<< shell:swift_ui

# >>> shell:swift_ui
# -------------------------------------------------------------------
# Release (App Store)
# -------------------------------------------------------------------

# Archives the iPhone app and the Mac app (Catalyst) in Release, signed by
# the project's team, into target/archives. MODE says who uploads them:
#   just release          # `xcode`: both archives open in Xcode's Organizer,
#                         # to validate and upload there (Distribute App)
#   just release upload   # both go to App Store Connect from here
# `upload` needs the team's account signed in to Xcode. App Store Connect
# takes a build number once, so both archives get the one number of
# xtask/build_number.sh - the minutes since 2026-07-01 00:00 UTC, the same
# count Android's versionCode takes - whatever
# the project's CURRENT_PROJECT_VERSION says; BUILD_NUMBER=… sets another.
# Their version is Cargo.toml's: `_xcframework-fresh` writes it for Xcode
# (`_version-xcconfig`). A stale xcframework is rebuilt first.

# Archive the iPhone and the Mac app for the App Store; MODE: xcode (open them in Xcode) or upload
release MODE='xcode': _xcframework-fresh
    #!/usr/bin/env bash
    set -euo pipefail
    case "{{ MODE }}" in
        xcode | upload) ;;
        *) echo "Unknown mode '{{ MODE }}': xcode or upload." >&2; exit 1 ;;
    esac
    archives="target/archives"
    mkdir -p "$archives"
    build_number="$(xtask/build_number.sh)"
    version="$(sed -n 's/^MARKETING_VERSION = //p' "{{ VERSION_XCCONFIG }}")"
    echo "Version $version, build number $build_number"
    archive() {
        rm -rf "$archives/{{ SCHEME }}-$1.xcarchive"
        {{ XCODEBUILD }} -project "{{ XCODEPROJ }}" -scheme "{{ SCHEME }}" \
            -configuration Release -destination "$2" \
            -derivedDataPath "{{ DERIVED_DATA }}" \
            -archivePath "$archives/{{ SCHEME }}-$1.xcarchive" \
            -allowProvisioningUpdates \
            CURRENT_PROJECT_VERSION="$build_number" archive
    }
    archive ios 'generic/platform=iOS'
    archive mac 'generic/platform=macOS,variant=Mac Catalyst'
    if [ "{{ MODE }}" = "xcode" ]; then
        open "$archives/{{ SCHEME }}-ios.xcarchive" "$archives/{{ SCHEME }}-mac.xcarchive"
        echo "✅ Both archives are in Xcode's Organizer: Distribute App → App Store Connect, once each."
        exit 0
    fi
    options="$archives/ExportOptions.plist"
    cat > "$options" <<'PLIST'
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
        <key>method</key>
        <string>app-store-connect</string>
        <key>destination</key>
        <string>upload</string>
    </dict>
    </plist>
    PLIST
    for platform in ios mac; do
        rm -rf "$archives/export-$platform"
        xcodebuild -exportArchive \
            -archivePath "$archives/{{ SCHEME }}-$platform.xcarchive" \
            -exportOptionsPlist "$options" \
            -exportPath "$archives/export-$platform" \
            -allowProvisioningUpdates
    done
    echo "✅ Both builds are uploaded to App Store Connect."
# <<< shell:swift_ui

# >>> shell:swift_ui+kotlin
# One release for every store, under one build number: counted once
# (xtask/build_number.sh), handed to Google Play's bundle (`aab`, first: it
# fails early without the licence key) and to both App Store archives
# (`release`).

# Build Google Play's bundle and archive the iPhone and the Mac app, all under one build number; MODE as for release
release-all MODE='xcode':
    #!/usr/bin/env bash
    set -euo pipefail
    export BUILD_NUMBER="$(xtask/build_number.sh)"
    "{{ just_executable() }}" aab
    "{{ just_executable() }}" release "{{ MODE }}"
# <<< shell:swift_ui+kotlin

# The REPL shell on mock capabilities (fast domain prototyping).
cli *ARGS:
    cargo run -p shell_cli -- {{ ARGS }}

# -------------------------------------------------------------------
# Persistence
# -------------------------------------------------------------------

# Post-release path only: pre-release the owning V*__*.sql is edited in place
# (the rules of an Amboss app, LLM/LLM_REPO_MAP.md → Amboss).

# Draft an ADDITIVE migration from the schema drift (or fail if non-additive)
gen-migration:
    cargo xtask draft-migration

# -------------------------------------------------------------------
# Cleaning (build artifacts only)
# -------------------------------------------------------------------

# Remove every build output: target/ holds them all
clean:
    cargo clean

# >>> shell:swift_ui
# -------------------------------------------------------------------
# Purge (simulator app & state)
# -------------------------------------------------------------------

# Uninstall the app from the booted simulator.
ios-sim_purge_app: _sim_booted
    DEVICE_ID="$(xcrun simctl list devices booted | grep -oE '[A-F0-9-]{36}' | head -n1)"; \
    if [ -z "$DEVICE_ID" ]; then echo "No booted simulator found. Boot one in Simulator.app."; exit 1; fi; \
    echo "🔧 Uninstalling '{{ BUNDLE_ID }}' from device $DEVICE_ID..."; \
    xcrun simctl uninstall "$DEVICE_ID" "{{ BUNDLE_ID }}" || true; \
    echo "✅ Purged simulator app data for {{ BUNDLE_ID }}"

# Needed whenever a V*__*.sql was edited in place (pre-release policy):
# refinery checksums the migration text, so a database written by the
# previous text aborts startup.

# Drop the persisted app state, keeping the app installed.
ios-sim_purge_state: _sim_booted
    APP_DATA="$(xcrun simctl get_app_container booted {{ BUNDLE_ID }} data 2>/dev/null || true)"; \
    if [[ -n "$APP_DATA" ]]; then \
        STATE="$APP_DATA/Library/Application Support"; \
        rm -f "$STATE/{{ DB_NAME }}" "$STATE/{{ DB_NAME }}-wal" "$STATE/{{ DB_NAME }}-shm" || true; \
        echo "✅ Purged {{ DB_NAME }} for {{ BUNDLE_ID }}"; \
    else \
        echo "⚠️  {{ BUNDLE_ID }} is not installed on the booted simulator — nothing purged"; \
    fi

ios-sim_purge_all: ios-sim_purge_app ios-sim_purge_state
# <<< shell:swift_ui

# =====================================================================
#                                HELPERS
# =====================================================================
# (Prefixed with underscore to indicate internal use.)

vars:
    @echo "BUNDLE_ID={{ BUNDLE_ID }}"
    @echo "IOS_DEVICE_SDKROOT=${IOS_DEVICE_SDKROOT:-}" # shell:swift_ui,flutter
    @echo "IOS_SIMULATOR_SDKROOT=${IOS_SIMULATOR_SDKROOT:-}" # shell:swift_ui,flutter
    @echo "IPHONEOS_DEPLOYMENT_TARGET={{ IPHONEOS_DEPLOYMENT_TARGET_ENV }}" # shell:swift_ui,flutter
    @echo "DEVELOPER_DIR=${DEVELOPER_DIR:-}" # shell:swift_ui,flutter
    @echo "SIMULATOR_NAME={{ SIMULATOR_NAME }}" # shell:swift_ui,flutter

# >>> shell:swift_ui
_sim_booted:
    xcrun simctl bootstatus booted -b || true
# <<< shell:swift_ui

# >>> shell:swift_ui,flutter
# The simulator the recipes run on, booted, its UDID printed (all else goes to
# stderr): SIMULATOR_NAME's when it is set, else an available iPhone – a booted
# one first, then the newest iOS's – on an iOS no older than the app's minimum.
_simulator:
    #!/usr/bin/env bash
    set -euo pipefail
    list="$(mktemp)"
    xcrun simctl list devices available -j >"$list"
    picked="$(/usr/bin/python3 - "$list" "{{ SIMULATOR_NAME }}" "{{ IPHONEOS_DEPLOYMENT_TARGET_ENV }}" <<'PY'
    import json, re, sys
    runtimes = json.load(open(sys.argv[1]))["devices"]
    wanted, minimum = sys.argv[2], tuple(int(n) for n in sys.argv[3].split("."))
    def version(runtime):
        match = re.search(r"\.iOS-([0-9-]+)$", runtime)
        return tuple(int(n) for n in match.group(1).split("-")) if match else None
    candidates = [
        (device["state"] == "Booted", version(runtime), device)
        for runtime, devices in runtimes.items()
        if version(runtime) is not None and version(runtime) >= minimum
        for device in devices
        if (device["name"] == wanted if wanted else device["name"].startswith("iPhone"))
    ]
    if candidates:
        _, _, device = max(candidates, key=lambda candidate: candidate[:2])
        print(device["udid"], device["state"])
    PY
    )"
    rm -f "$list"
    if [ -z "$picked" ]; then
        echo "No available ${SIMULATOR_NAME:-iPhone} simulator on iOS {{ IPHONEOS_DEPLOYMENT_TARGET_ENV }} or later. Create one in Xcode (Window → Devices and Simulators) or set SIMULATOR_NAME." >&2
        exit 1
    fi
    read -r udid state <<<"$picked"
    if [ "$state" != "Booted" ]; then
        # A simulator that booted meanwhile refuses: that is no failure.
        if ! out="$(xcrun simctl boot "$udid" 2>&1)" && ! grep -q "current state: Booted" <<<"$out"; then
            echo "$out" >&2
            exit 1
        fi
    fi
    xcrun simctl bootstatus "$udid" -b >&2
    echo "$udid"

# Build with a clean env (optional helper)
# Usage:

# just _build_with_ios_env --package myapp_shell_bridge --target aarch64-apple-ios-sim
_build_with_ios_env +FLAGS:
    @set -eu
    # Build in a clean env to avoid leaked IPHONEOS_DEPLOYMENT_TARGET, etc.
    # DEVELOPER_DIR passes through: it is how the dev shell pins its Xcode.
    env -i \
        PATH="$PATH" \
        HOME="$HOME" \
        USER="$USER" \
        ${DEVELOPER_DIR:+DEVELOPER_DIR="$DEVELOPER_DIR"} \
        CARGO_HOME="${CARGO_HOME:-$HOME/.cargo}" \
        RUSTUP_HOME="${RUSTUP_HOME:-$HOME/.rustup}" \
        IOS_SIMULATOR_SDKROOT="$(xcrun --sdk iphonesimulator --show-sdk-path)" \
        IOS_DEVICE_SDKROOT="$(xcrun --sdk iphoneos --show-sdk-path)" \
        IPHONEOS_DEPLOYMENT_TARGET="{{ IPHONEOS_DEPLOYMENT_TARGET_ENV }}" \
        cargo build -vv {{ FLAGS }}
# <<< shell:swift_ui,flutter
