#!/usr/bin/env bash
# The test of the template: what a copy holds before `init`, and what
# `xtask/init.sh` makes of it. Run from anywhere: `just test-init`.
set -euo pipefail

template="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=0

fail() {
    echo "FAIL: $1" >&2
    failures=$((failures + 1))
}

# has <file> <fixed text> <what>
has() {
    grep -qF -- "$2" "$1" 2>/dev/null || fail "$3 ($1 lacks: $2)"
}

# The general rules are the checkout beside the template, or RULES=<folder>.
rules="${RULES:-$(cd "$template/.." && pwd)/llm_rules}"

# The headings the rules' project template asks of `LLM/LLM_PROJECT.md`:
# the `## ` lines of the markdown block under its "required headings".
required_headings() {
    awk '/^## `LLM\/LLM_PROJECT.md` — required headings/ { section = 1; next }
        section && /^```/ { if (block) exit; block = 1; next }
        section && block && /^## / { sub(/^## /, ""); print }' \
        "$rules/LLM_GENERAL/LLM_PROJECT_TEMPLATE.md"
}

# Scenario: the rules are wired. `AGENTS.md` imports the general rules
# and the two project files, and `LLM/LLM_PROJECT.md` holds every heading
# the general rules' project template asks for — read from the template,
# so a heading added there is asked for here.
rules_are_wired() {
    local root="$1"
    has "$root/AGENTS.md" "/llm_rules/LLM_RULES.md" "the general rules are imported"
    has "$root/AGENTS.md" "The latest version read was v" "the version read is named"
    has "$root/AGENTS.md" "/LLM_AMBOSS_APP_RULES.md" "Amboss's rules are imported"
    has "$root/AGENTS.md" "@LLM/LLM_PROJECT.md" "the project file is imported"
    has "$root/AGENTS.md" "@LLM/LLM_REPO_MAP.md" "the repo map is imported"
    local headings heading
    headings="$(required_headings 2>/dev/null || true)"
    [ -n "$headings" ] || fail "the rules' project template names no heading ($rules)"
    while IFS= read -r heading; do
        [ -z "$heading" ] || grep -qxF -- "## $heading" "$root/LLM/LLM_PROJECT.md" \
            || fail "LLM/LLM_PROJECT.md lacks the heading: $heading"
    done <<<"$headings"
    local file
    for file in LLM_REPO_MAP LLM_AREA_PATTERNS LLM_REFERENCES LLM_PROJECT_USER_TESTING; do
        [ -s "$root/LLM/$file.md" ] || fail "LLM/$file.md is missing"
    done
    [ ! -e "$root/CLAUDE.md" ] || fail "a CLAUDE.md exists: AGENTS.md would not be read"
}

rules_are_wired "$template"

# lacks <file> <fixed text> <what>
lacks() {
    if grep -qF -- "$2" "$1" 2>/dev/null; then fail "$3 ($1 holds: $2)"; fi
}

# The real path: nix takes none through a symlink (/tmp).
work="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$work"' EXIT

# A copy of the template as someone starting an app has it: the files,
# without the template's history and without build output. Each file is
# new (`-m`): the copies share one target folder, and a build script whose
# input kept the template's old time would not run again.
copy_of_template() {
    local to="$work/$1"
    mkdir -p "$to"
    # The template as a clone holds it: without build output (any target/,
    # build/ or .dart_tool/) and without the code `just flutter-gen`
    # generates, which a run of the template's own leaves.
    (cd "$template" && tar -cf - --exclude=./.git --exclude=./.jj --exclude=./.direnv \
        --exclude=target --exclude=build --exclude=.dart_tool --exclude=.flutter-plugins-dependencies \
        --exclude=./shells/shell_flutter/lib/i18n_generated --exclude=./shells/shell_flutter/lib/schema .) \
        | (cd "$to" && tar -xmf -)
    # Build output a copy may hold: nothing in it is the app's to rename.
    mkdir -p "$to/target/debug"
    echo "MyApp" >"$to/target/debug/libmyapp_bridge.a"
    echo "$to"
}

init() {
    local root="$1"
    shift
    (cd "$root" && bash xtask/init.sh "$@" >"$root.log" 2>&1 </dev/null)
}

named="$(copy_of_template named)"
init "$named" --name tally_board --display-name TallyBoard --bundle-id org.example.tally \
    --author "Ada Example" --amboss /opt/src/amboss --rules /opt/src/llm_rules --licence MIT \
    || fail "init failed on a copy: $(cat "$named.log")"

# Scenario: a named copy holds no placeholder — not in a file's text, not
# in a file's or a directory's name.
left="$(grep -rIl --exclude-dir=target -e myapp -e MyApp "$named" || true)"
[ -z "$left" ] || fail "the placeholder is left in: $left"
left="$(find "$named" -path "$named/target" -prune -o \( -name '*myapp*' -o -name '*MyApp*' \) -print)"
[ -z "$left" ] || fail "the placeholder is left in the name of: $left"

# Scenario: build output is left alone.
[ -f "$named/target/debug/libmyapp_bridge.a" ] || fail "a file under target/ was renamed"
has "$named/target/debug/libmyapp_bridge.a" "MyApp" "a file under target/ was rewritten"

# Scenario: the app's name is everywhere the template's was — the crates,
# the Xcode project, the bundle id of every shell.
has "$named/justfile" "BUNDLE_ID := env('BUNDLE_ID', 'org.example.tally')" "the recipes take the bundle id"
has "$named/justfile" "BRIDGE_CRATE := 'tally_board_shell_bridge'" "the recipes name the bridge crate"
has "$named/justfile" "SCHEME := 'TallyBoard'" "the recipes name the scheme"
has "$named/Cargo.toml" 'app_id = "org.example.tally"' "Amboss's app id is the bundle id"
has "$named/Cargo.toml" 'authors = ["Ada Example"]' "the author is the app's"
[ -f "$named/shells/shell_swift_ui/TallyBoard.xcodeproj/project.pbxproj" ] || fail "the Xcode project is not renamed"
has "$named/shells/shell_swift_ui/TallyBoard.xcodeproj/project.pbxproj" "PRODUCT_BUNDLE_IDENTIFIER = org.example.tally;" "the Xcode project takes the bundle id"
has "$named/shells/shell_kotlin/app/build.gradle.kts" 'namespace = "org.example.tally"' "the Android namespace is the bundle id"

# Scenario: the Flutter app's id is the bundle id with `.flutter`, on
# Android and on iOS: it installs beside the native app of its platform.
has "$named/shells/shell_flutter/android/app/build.gradle.kts" 'applicationId = "org.example.tally.flutter"' "the Flutter app's Android id is its own"
has "$named/shells/shell_flutter/ios/Runner.xcodeproj/project.pbxproj" "PRODUCT_BUNDLE_IDENTIFIER = org.example.tally.flutter;" "the Flutter app's iOS bundle id is its own"
lacks "$named/shells/shell_flutter/ios/Runner.xcodeproj/project.pbxproj" "PRODUCT_BUNDLE_IDENTIFIER = org.example.tally;" "the Flutter app's iOS bundle id is the native app's"

# Scenario: local folders are written as given.
has "$named/Cargo.toml" 'amboss_core = { path = "/opt/src/amboss/core" }' "Amboss is taken from the folder given"
if grep -qE '^amboss[a-z0-9_]* = .*git = ' "$named/Cargo.toml"; then fail "Amboss's git lines stay beside the folder's"; fi
[ "$(grep -cE '^amboss[a-z0-9_]* = .*path = "/opt/src/amboss/' "$named/Cargo.toml")" = 8 ] || fail "not every Amboss crate is taken from the folder"
has "$named/AGENTS.md" "@/opt/src/llm_rules/LLM_RULES.md" "the rules are imported from the folder given"
has "$named/AGENTS.md" "@/opt/src/amboss/LLM_AMBOSS_APP_RULES.md" "Amboss's rules are imported from the folder given"
has "$named/AGENTS.md" "defined in /opt/src/llm_rules/LLM_RULES.md" "the rules' folder is named"
rules_are_wired "$named"

# Scenario: the chosen licence is written, the template's is gone.
has "$named/Cargo.toml" 'license = "MIT"' "the manifest names the licence"
has "$named/LICENSE" "Ada Example" "the licence names the app's author"
lacks "$named/LICENSE" "Patrick" "the template's owner is not the app's"

# Scenario: the script and its recipes are removed, and the recipes that
# stay still parse.
[ ! -e "$named/xtask/init.sh" ] || fail "init.sh stays after its run"
[ ! -e "$named/xtask/tests" ] || fail "init's test stays after its run"
lacks "$named/justfile" "init" "the init recipes stay"
if command -v just >/dev/null; then
    (cd "$named" && just --summary >/dev/null 2>&1) || fail "the justfile no longer parses"
fi

# Scenario: the template's own plan and readme are not the app's.
[ ! -e "$named/plan/todos/todos_for_mvp/skeleton.md" ] || fail "the template's plan stays"
lacks "$named/todo.md" "skeleton" "the template's todo stays"
has "$named/README.md" "# TallyBoard" "the readme is the app's"
has "$named/README.md" "MIT" "the readme names the licence"
lacks "$named/README.md" "just init" "the readme still says to run init"
[ -d "$named/plan/todos/todos_for_mvp" ] || fail "the plan's folders are gone"

# Scenario: a GitHub reference replaces the path — Amboss as cargo's
# `git =`, the rules as the online copy; another licence than MIT leaves
# its text to the author.
online="$(copy_of_template online)"
init "$online" --name ledger --display-name Ledger --bundle-id org.example.ledger \
    --author "Ada Example" --amboss github --rules github --licence Apache-2.0 \
    || fail "init failed with GitHub references: $(cat "$online.log")"
grep -q '^amboss_core = { git = "https://github.com/' "$online/Cargo.toml" || fail "Amboss is not taken from GitHub"
if grep -qE '^amboss[a-z0-9_]* = .*path = ' "$online/Cargo.toml"; then fail "Amboss's path lines stay beside the git ones"; fi
[ "$(grep -cE '^amboss[a-z0-9_]* = .*git = ' "$online/Cargo.toml")" = 8 ] || fail "not every Amboss crate is taken from GitHub"
if grep -q '^@.*llm_rules' "$online/AGENTS.md"; then fail "a local import of the rules stays"; fi
if grep -q '^@.*amboss' "$online/AGENTS.md"; then fail "a local import of Amboss's rules stays"; fi
lacks "$online/LLM/LLM_REPO_MAP.md" "../amboss" "the repo map names a folder that is not there"
has "$online/AGENTS.md" "https://github.com/patmuk/llm_rules" "the rules' online copy is named"
lacks "$online/AGENTS.md" "imported below" "the rules are said to be imported, with no import"
lacks "$online/AGENTS.md" "If the directory is missing" "a missing folder is spoken of, with no folder"
has "$online/Cargo.toml" 'license = "Apache-2.0"' "the manifest names the licence"
[ ! -e "$online/LICENSE" ] || fail "the template's MIT text stays under another licence"

# Scenario: a derived name — the display name and the bundle id follow
# from the name when not given.
derived="$(copy_of_template derived)"
init "$derived" --name tally_board --author "Ada Example" --amboss ../amboss --rules ../llm_rules --licence MIT \
    || fail "init failed with derived names: $(cat "$derived.log")"
has "$derived/justfile" "SCHEME := 'TallyBoard'" "the display name follows from the name"
has "$derived/Cargo.toml" 'app_id = "app.tallyboard"' "the bundle id follows from the name"

# Scenario: a name that holds the placeholder is taken as given, not
# replaced a second time.
nested="$(copy_of_template nested)"
init "$nested" --name myapp2 --author "Ada Example" --amboss ../amboss --rules ../llm_rules --licence MIT \
    || fail "init failed on a name that holds the placeholder: $(cat "$nested.log")"
has "$nested/Cargo.toml" 'app_id = "app.myapp2"' "a bundle id that holds the placeholder is rewritten"
has "$nested/justfile" "BRIDGE_CRATE := 'myapp2_shell_bridge'" "a name that holds the placeholder is rewritten"
has "$nested/justfile" "SCHEME := 'Myapp2'" "the display name of such a name"

# Scenario: through its recipe an answer of two words stays one answer.
if command -v just >/dev/null; then
    recipe="$(copy_of_template recipe)"
    (cd "$recipe" && just init --name ledger --author "Ada Example" --amboss ../amboss --rules ../llm_rules \
        --licence MIT >"$recipe.log" 2>&1 </dev/null) || fail "just init failed: $(cat "$recipe.log")"
    has "$recipe/Cargo.toml" 'authors = ["Ada Example"]' "the recipe hands a two-word answer on"
fi

# Scenario: a bundle id one of the stores would refuse is refused.
dashed="$(copy_of_template dashed)"
if init "$dashed" --name ledger --bundle-id org.my-site.ledger --author "Ada Example" \
    --amboss ../amboss --rules ../llm_rules --licence MIT; then
    fail "a bundle id Android refuses was taken"
fi

# Scenario: a folder with a space in its path is refused; ~ is the home folder.
spaced="$(copy_of_template spaced)"
if init "$spaced" --name ledger --author "Ada Example" --amboss "../my code/amboss" --rules ../llm_rules --licence MIT; then
    fail "a folder with a space was taken"
fi
home="$(copy_of_template home)"
init "$home" --name ledger --author "Ada Example" --amboss '~/src/amboss' --rules ../llm_rules --licence MIT \
    || fail "init failed on a folder under ~: $(cat "$home.log")"
has "$home/Cargo.toml" "amboss_core = { path = \"$HOME/src/amboss/core\" }" "~ is written as the home folder"

# Scenario: a name that is no crate name is refused and nothing changes.
refused="$(copy_of_template refused)"
if init "$refused" --name 9Bad-Name --author "Ada Example" --amboss ../amboss --rules ../llm_rules --licence MIT; then
    fail "a name that is no crate name was taken"
fi
[ -f "$refused/xtask/init.sh" ] || fail "a refused run removed the script"
has "$refused/Cargo.toml" 'app_id = "app.myapp"' "a refused run changed the manifest"

# Scenario: a name or a bundle id that a language of the app takes as a
# keyword is refused: cargo takes no Rust keyword as a package name
# (`type`); the bundle id is the Kotlin package (`fun`) and the Android
# namespace, written in Java (`int`).
# refused_as_keyword <copy> <answers>…
refused_as_keyword() {
    local copy
    copy="$(copy_of_template "$1")"
    shift
    if init "$copy" "$@" --author "Ada Example" --amboss ../amboss --rules ../llm_rules --licence MIT; then
        fail "a keyword was taken: $*"
    fi
}
refused_as_keyword keyword_rust --name type
refused_as_keyword keyword_kotlin --name ledger --bundle-id app.fun.ledger
refused_as_keyword keyword_java --name ledger --bundle-id org.int.ledger

# Scenario: without a terminal a missing answer is an error, not a wait.
silent="$(copy_of_template silent)"
if init "$silent" --name ledger </dev/null; then fail "a run without answers and without a terminal went on"; fi

# Scenario: a named copy builds, its sample with it; `remove-sample`
# leaves the general wiring, which builds too (the app model, the
# runtime, the bridge, the shells' clients), and no trace of the sample.
# Amboss is the checkout beside the template, or AMBOSS=<folder>.
amboss="${AMBOSS:-$(cd "$template/.." && pwd)/amboss}"
built="$(copy_of_template built)"
init "$built" --name tally_board --author "Ada Example" --amboss "$amboss" --rules ../llm_rules --licence MIT \
    || fail "init failed on the copy to build: $(cat "$built.log")"
has "$built.log" "just remove-sample" "init's message names the sample's removal"
# check_build <what>: the Rust of the copy tests and lints clean.
check_build() {
    (cd "$built" && CARGO_TARGET_DIR="$template/target/init_test" cargo test --workspace >"$built.build.log" 2>&1 \
        && CARGO_TARGET_DIR="$template/target/init_test" cargo clippy --workspace --all-targets -- -D warnings \
            >>"$built.build.log" 2>&1) || fail "$1 does not build: $(tail -20 "$built.build.log")"
}
check_build "the named copy"
(cd "$built" && CARGO_TARGET_DIR="$template/target/init_test" bash xtask/remove_sample.sh >"$built.remove.log" 2>&1) \
    || fail "remove-sample failed: $(cat "$built.remove.log")"
left="$(find "$built/app_core" "$built/app_wiring" "$built/shells" "$built/tests" -iname '*todo*' -print)"
[ -z "$left" ] || fail "the sample's files stay: $left"
left="$(grep -rIil todo "$built/app_core" "$built/app_wiring" "$built/shells" "$built/tests" || true)"
[ -z "$left" ] || fail "the sample is named in: $left"
for file in app_core/src/domain/app_model.rs app_core/src/api/mod.rs app_wiring/src/runtime/start.rs \
    app_wiring/tally_board_shell_bridge/src/runtime.rs app_wiring/migrations/sql_migrations/V001__app.sql \
    shells/shell_swift_ui/TallyBoard/RootScreen.swift shells/shell_swift_ui/TallyBoard/Core/CoreClient.swift \
    shells/shell_swift_ui/TallyBoardTests/CoreClientTests.swift shells/shell_flutter/lib/ui/root_screen.dart \
    shells/shell_flutter/lib/core/core_client.dart shells/shell_flutter/integration_test/launch_test.dart shells/shell_cli/src/main.rs \
    app_wiring/tests/schema.rs; do
    [ -f "$built/$file" ] || fail "remove-sample removed a general file: $file"
done
for folder in app_core/src/domain app_core/src/views app_wiring/migrations/sql_migrations \
    tests/shell_integration_tests/tests; do
    [ -d "$built/$folder" ] || fail "remove-sample removed the layout's folder: $folder"
done
[ ! -e "$built/xtask/remove_sample.sh" ] || fail "remove_sample.sh stays after its run"
lacks "$built/justfile" "remove-sample" "the recipe remove-sample stays"
lacks "$built/app_core/presentation/Cargo.toml" "serde" "the title rule's crates stay"
lacks "$built/app_core/presentation/Cargo.toml" "pretty_assertions" "the title rule's crates stay"
lacks "$built/app_wiring/i18n/Cargo.toml" "amboss_core" "the refused title's test crate stays"
if command -v just >/dev/null; then
    (cd "$built" && just --summary >/dev/null 2>&1) || fail "the justfile no longer parses after remove-sample"
fi
check_build "the copy without its sample"
# The Flutter shell of the copy, where the dev shell has Flutter: generated,
# analysed, its tests run (the build hook builds the bridge with rustup's
# cargo). The integration tests need a simulator and are not run.
check_flutter() {
    if ! command -v flutter >/dev/null || ! command -v just >/dev/null; then
        echo "init test: no flutter or just here, the Flutter shell is not checked" >&2
        return 0
    fi
    (cd "$built" && export CARGO_TARGET_DIR="$template/target/init_test" PATH="$PATH:$HOME/.cargo/bin" \
        && just flutter-gen && cd shells/shell_flutter && dart analyze --fatal-infos && flutter test) \
        >"$built.flutter.log" 2>&1 || fail "$1: its Flutter shell does not pass: $(tail -20 "$built.flutter.log")"
}
check_flutter "the copy without its sample"

# Scenario: an unknown shell and an empty choice are refused, nothing changes.
# refused_choice <copy> <shells>
refused_choice() {
    local copy
    copy="$(copy_of_template "$1")"
    if init "$copy" --name ledger --author "Ada Example" --amboss "$amboss" --rules ../llm_rules --licence MIT --shells "$2"; then
        fail "a choice of shells was taken: '$2'"
    fi
    [ -f "$copy/xtask/init.sh" ] || fail "a refused choice of shells removed the script"
    [ -d "$copy/shells/shell_flutter" ] || fail "a refused choice of shells removed a shell"
}
refused_choice choice_unknown swift_ui,compose
refused_choice choice_empty ""
refused_choice choice_comma ,

# Scenario: the shells may be separated by any blank, a tab too.
tabbed="$(copy_of_template choice_tab)"
init "$tabbed" --name ledger --author "Ada Example" --amboss "$amboss" --rules ../llm_rules --licence MIT \
    --shells "swift_ui,"$'\t'"kotlin" || fail "a tab between the shells was refused: $(cat "$tabbed.log")"
[ -d "$tabbed/shells/shell_swift_ui" ] && [ -d "$tabbed/shells/shell_kotlin" ] && [ ! -e "$tabbed/shells/shell_flutter" ] \
    || fail "a tab between the shells lost the choice"

# Scenario: a shell was removed before init ran: init keeps the others by
# default; a choice that names the removed one is refused, nothing changes.
before="$(copy_of_template choice_before)"
(cd "$before" && bash xtask/remove_shell.sh kotlin >"$before.shell.log" 2>&1) \
    || fail "remove-shell before init failed: $(cat "$before.shell.log")"
if init "$before" --name ledger --author "Ada Example" --amboss "$amboss" --rules ../llm_rules --licence MIT \
    --shells kotlin; then
    fail "a shell that was removed was taken"
fi
[ -d "$before/shells/shell_swift_ui" ] || fail "a refused choice removed another shell"
init "$before" --name ledger --author "Ada Example" --amboss "$amboss" --rules ../llm_rules --licence MIT \
    || fail "init failed after remove-shell: $(cat "$before.log")"
[ -d "$before/shells/shell_swift_ui" ] && [ -d "$before/shells/shell_flutter" ] || fail "init removed a shell that was not named"

# chosen <copy> <shells>: a copy whose init kept these shells.
chosen() {
    local copy
    copy="$(copy_of_template "$1")"
    init "$copy" --name tally_board --display-name TallyBoard --bundle-id org.example.tally \
        --author "Ada Example" --amboss "$amboss" --rules ../llm_rules --licence MIT --shells "$2" \
        || fail "init --shells $2 failed: $(cat "$copy.log")"
    echo "$copy"
}

# only_these_shells <copy> <shells>: what the copy holds is for these
# shells alone – no file names another, no recipe, no toolchain is left of
# it – and what they need is there.
only_these_shells() {
    local copy="$1" shells=",$2," shell word left
    for shell in swift_ui:swift kotlin:kotlin flutter:flutter; do
        word="${shell#*:}"
        shell="${shell%%:*}"
        if [[ "$shells" == *",$shell,"* ]]; then
            [ -d "$copy/shells/shell_$shell" ] || fail "$2: shell_$shell is gone"
            [ -f "$copy/xtask/src/shells/$shell.rs" ] || fail "$2: xtask's part of $shell is gone"
            has "$copy/LLM/LLM_PROJECT.md" "\`$word\`" "$2: the stack $word is gone"
            continue
        fi
        left="$(grep -rIl --exclude-dir=target --exclude=remove_shell.sh "shell_$shell" "$copy" || true)"
        [ -z "$left" ] || fail "$2: shell_$shell is named in: $left"
        [ ! -e "$copy/shells/shell_$shell" ] || fail "$2: shell_$shell stays"
        [ ! -e "$copy/xtask/src/shells/$shell.rs" ] || fail "$2: xtask's part of $shell stays"
        left="$(grep -rIlE "(#|//|<!--).*shell:$shell( |\$)" --exclude-dir=target --exclude=remove_shell.sh "$copy" || true)"
        [ -z "$left" ] || fail "$2: a part only $shell needs stays in: $left"
        lacks "$copy/LLM/LLM_PROJECT.md" "\`$word\`" "$2: the stack $word stays"
        # The docs speak of no command, no section and no scope of it.
        case "$shell" in
            swift_ui) word='swiftui|swift ui|xcodebuild -|just (xcframework|run-ios)|swift_ui' ;;
            kotlin) word='compose|just android|gradlew' ;;
            flutter) word='flutter' ;;
        esac
        left="$(cat "$copy"/LLM/*.md | grep -iE "$word" | grep -vE '<!--' || true)"
        [ -z "$left" ] || fail "$2: the docs speak of $shell: $left"
        # The recipes say nothing of it, variables and comments included.
        case "$shell" in
            swift_ui) word='swift|xcframework|XCODEPROJ|SCHEME|run-(ios|mac|device)' ;;
            kotlin) word='kotlin|gradlew|ANDROID_|BRIDGE_SO' ;;
            flutter) word='flutter|dart' ;;
        esac
        left="$(grep -vE 'shell:[a-z]|remove.shell|^# Remove a shell' "$copy/justfile" | grep -iE "$word" || true)"
        [ -z "$left" ] || fail "$2: the justfile speaks of $shell: $left"
    done
    case "$shells" in
        *swift_ui* | *flutter*) [ -f "$copy/nix/apple.nix" ] && [ -f "$copy/shells/MinimumOS.xcconfig" ] || fail "$2: Apple's toolchain is gone" ;;
        *)
            [ ! -e "$copy/nix/apple.nix" ] && [ ! -e "$copy/shells/MinimumOS.xcconfig" ] || fail "$2: Apple's toolchain stays"
            lacks "$copy/flake.nix" "apple.nix" "$2: Apple's toolchain stays"
            lacks "$copy/flake.nix" "nixpkgs-unstable" "$2: Apple's input stays"
            lacks "$copy/flake.lock" "nixpkgs-unstable" "$2: Apple's input stays"
            lacks "$copy/rust-toolchain.toml" "apple-ios" "$2: Apple's targets stay"
            ;;
    esac
    case "$shells" in
        *kotlin* | *flutter*) [ -f "$copy/nix/android.nix" ] || fail "$2: Android's toolchain is gone" ;;
        *)
            [ ! -e "$copy/nix/android.nix" ] || fail "$2: Android's toolchain stays"
            lacks "$copy/flake.nix" "android-nixpkgs" "$2: Android's toolchain stays"
            lacks "$copy/flake.lock" "android" "$2: Android's input stays"
            lacks "$copy/rust-toolchain.toml" "android" "$2: Android's targets stay"
            ;;
    esac
    case "$shells" in
        *flutter*) [ -f "$copy/nix/flutter.nix" ] || fail "$2: Flutter's toolchain is gone" ;;
        *) [ ! -e "$copy/nix/flutter.nix" ] || fail "$2: Flutter's toolchain stays" ;;
    esac
    case "$2" in
        *,*) [ -f "$copy/xtask/remove_shell.sh" ] || fail "$2: remove_shell.sh is gone" ;;
        *)
            [ ! -e "$copy/xtask/remove_shell.sh" ] || fail "$2: remove_shell.sh stays with one shell left"
            left="$(grep -rIlE 'shell:(swift_ui|kotlin|flutter)|remove.shell' --exclude-dir=target "$copy" || true)"
            [ -z "$left" ] || fail "$2: marks stay with one shell left: $left"
            ;;
    esac
    if command -v just >/dev/null; then
        # What `just` lists is what the shells named have, no more.
        local recipe recipes
        recipes=" $(cd "$copy" && just --summary 2>&1) " || fail "$2: the justfile no longer parses: $recipes"
        for recipe in swift_ui:xcframework swift_ui:run-ios swift_ui:release kotlin:android kotlin:apk flutter:flutter-gen flutter:flutter-test; do
            if [[ "$shells" == *",${recipe%%:*},"* ]]; then
                [[ "$recipes" == *" ${recipe#*:} "* ]] || fail "$2: the recipe ${recipe#*:} is gone"
            else
                [[ "$recipes" != *" ${recipe#*:} "* ]] || fail "$2: the recipe ${recipe#*:} stays"
            fi
        done
    fi
    if command -v nix >/dev/null; then
        # The flake's own system; the lock must need no change.
        nix eval --raw --no-update-lock-file "path:$copy#devShells.aarch64-darwin.default.drvPath" >"$copy.nix.log" 2>&1 \
            || fail "$2: the flake does not evaluate: $(tail -5 "$copy.nix.log")"
    fi
}

# Scenario: without a choice every shell stays.
only_these_shells "$named" swift_ui,kotlin,flutter

# Scenario: each choice of shells leaves what those shells need and nothing
# of the others; the Rust builds, with the sample and without it.
for choice in swift_ui kotlin flutter swift_ui,kotlin; do
    built="$(chosen "choice_${choice//,/_}" "$choice")"
    only_these_shells "$built" "$choice"
    check_build "the copy with $choice"
    (cd "$built" && CARGO_TARGET_DIR="$template/target/init_test" bash xtask/remove_sample.sh >"$built.remove.log" 2>&1) \
        || fail "remove-sample failed with $choice: $(cat "$built.remove.log")"
    left="$(grep -rIil todo "$built/app_core" "$built/app_wiring" "$built/shells" "$built/tests" || true)"
    [ -z "$left" ] || fail "the sample is named with $choice in: $left"
    check_build "the copy with $choice without its sample"
    if [ "$choice" = flutter ]; then check_flutter "the copy with Flutter alone"; fi
done

# Scenario: a shell removed later leaves what init with that choice leaves,
# in either order; the last one is not removed, nor one that is not there.
# removed_later <copy> <shells left> <shell>…
removed_later() {
    local left="$2" later at_init shell
    later="$(chosen "$1" swift_ui,kotlin,flutter)"
    at_init="$(chosen "$1_at_init" "$left")"
    shift 2
    for shell in "$@"; do
        (cd "$later" && bash xtask/remove_shell.sh "$shell" >"$later.shell.log" 2>&1) \
            || fail "remove-shell $shell failed: $(cat "$later.shell.log")"
    done
    diff -r "$later" "$at_init" >"$later.diff" || fail "removed later, $left differs: $(head -20 "$later.diff")"
}
removed_later later_flutter swift_ui,kotlin flutter
removed_later later_swift kotlin,flutter swift_ui
removed_later later_kotlin swift_ui kotlin flutter
removed_later later_two kotlin flutter swift_ui
# The pairs no choice above builds: what is left is theirs alone.
only_these_shells "$work/later_swift_at_init" kotlin,flutter
only_these_shells "$(chosen choice_swift_flutter swift_ui,flutter)" swift_ui,flutter
later="$work/later_flutter"
for shell in flutter compose; do
    if (cd "$later" && bash xtask/remove_shell.sh "$shell" >/dev/null 2>&1); then fail "remove-shell $shell went on"; fi
done

if [ "$failures" -gt 0 ]; then
    echo "$failures failed" >&2
    exit 1
fi
echo "ok"
