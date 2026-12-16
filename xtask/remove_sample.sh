#!/usr/bin/env bash
# Removes the sample app (a list of todos) and keeps the general wiring:
# the app model, the runtime, the bridge, the shells' clients and themes.
# Every file of the sample carries `todo` in its name and goes; the files
# that list it are rewritten to their empty forms. Then this script and
# its recipe (`just remove-sample`) go too.
#
#   xtask/remove_sample.sh
#
# Needs bash, perl, find, cargo.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

[ -f app_core/src/domain/todo_model.rs ] \
    || { echo "remove-sample: no sample here (app_core/src/domain/todo_model.rs is gone)" >&2; exit 1; }

# The sample's files: `todo` in their names, under the app's parts.
find app_core app_wiring shells tests \( -name target -o -name build -o -name .gradle \) -prune \
    -o -type f -iname '*todo*' -print0 | xargs -0 rm -f

# rewrite <file> <perl substitution>: in place, the file read whole.
rewrite() {
    perl -0pi -e "$2" "$1"
}

# The listing files, to their empty forms.
rewrite app_core/src/api/mod.rs \
    's/, "src\/domain\/todo_model\.rs"//; s/views: \[[^\]]*\]/views: []/; s/order_groups: \[[^\]]*\]/order_groups: []/'
rewrite app_core/src/domain/mod.rs 's/pub mod todo_model;\n//'
rewrite app_core/src/views/mod.rs 's/\n\npub mod todo_list;\n/\n/'
rewrite app_core/presentation/src/lib.rs 's/pub mod todo_title;\n//'
# The title rule's crates: its derives and its tests' diffs.
rewrite app_core/presentation/Cargo.toml 's/\nserde\.workspace = true\n/\n/; s/\n\[dev-dependencies\]\npretty_assertions\.workspace = true\n//'
# The refused title's test crate.
rewrite app_wiring/i18n/Cargo.toml 's/\n\[dev-dependencies\]\n(#[^\n]*\n)*amboss_core\.workspace = true\n//'
rewrite app_wiring/i18n/src/lib.rs 's/\nmod todo;\n//; s/\(error: &ProcessingError\)/(_error: &ProcessingError)/; s/todo::refusal\(error\)/None/'
for catalog in app_wiring/i18n/locales/*.ftl; do
    rewrite "$catalog" "s/^app-title = .*\$/app-title = MyApp/m; s/\n# The sample app's texts\..*/\n/s"
done
rewrite shells/shell_cli/src/main.rs \
    's/\nmod todo_commands;\n//; s/&\[todo_commands::PART\]/&[]/; s/\n\n\/\/ >>> sample.*?\/\/ <<< sample\n/\n/s'
rewrite shells/shell_cli/Cargo.toml 's/\ntime = [^\n]*\n/\n/'
rewrite shells/rust_shell_client/src/lib.rs 's/\n\n\/\/ >>> sample.*?\/\/ <<< sample\n/\n/s'
# >>> shell:swift_ui
cat >shells/shell_swift_ui/MyApp/RootScreen.swift <<'SWIFT'
import SwiftUI

/// The app's first screen.
struct RootScreen: View {
    /// The views this screen shows first, named at the open: they come with
    /// its answer, so the screen shows without waiting for a pull.
    static let views: [OpenView] = []

    var body: some View {
        Text(ShellPhrase.appTitle.text)
            .font(Theme.Text.body)
    }
}
SWIFT
# <<< shell:swift_ui
# >>> shell:kotlin
root_kt="$(find shells/shell_kotlin/app/src/main -name RootScreen.kt)"
package="$(sed -n 's/^package //p' "$root_kt")"
cat >"$root_kt" <<KOTLIN
package $package

import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalContext
import ${package%.ui}.core.CoreClient
import ${package%.ui}.schema.OpenView
import ${package%.ui}.schema.ShellPhrase_AppTitle
import ${package%.ui}.schema.text

/** The views the first screen shows first, named at the open: they come with its answer, so the screen shows without waiting for a pull. */
val rootScreenViews: List<OpenView> = emptyList()

/** The app's first screen. */
@Composable
@Suppress("UNUSED_PARAMETER")
fun RootScreen(client: CoreClient) {
    Text(ShellPhrase_AppTitle.text(LocalContext.current), style = Texts.body)
}
KOTLIN
# <<< shell:kotlin
# >>> shell:flutter
cat >shells/shell_flutter/lib/ui/root_screen.dart <<'DART'
import 'package:flutter/material.dart';

import '../core/core_client.dart';
import '../i18n_generated/l10n/app_localizations.dart';
import '../schema/app.dart';
import 'theme.dart';

/// The app's first screen.
class RootScreen extends StatelessWidget {
  const RootScreen({super.key, required this.client});

  final CoreClient client;

  /// The views this screen shows first, named at the open: they come with
  /// its answer, so the screen shows without waiting for a pull.
  static final List<OpenViewT> views = [];

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Text(AppLocalizations.of(context).appTitle, style: Texts.body),
    ),
  );
}
DART
# <<< shell:flutter

# The docs' parts on the sample.
for doc in README.md LLM/*.md; do
    rewrite "$doc" 's/\n<!-- >>> sample -->.*?<!-- <<< sample -->\n//gs'
done

# Folders the sample alone filled go; the layout's stay.
find app_core app_wiring shells tests \( -name target -o -name build -o -name .gradle \) -prune \
    -o -type d -empty -print0 | xargs -0 rmdir 2>/dev/null || true
mkdir -p app_core/src/domain app_core/src/views app_wiring/migrations/sql_migrations \
    tests/shell_integration_tests/tests

# >>> shell:flutter
# The fixtures the bridge writes for the Flutter shell's tests hold the
# schema, which the sample's removal changed: written afresh.
bridge="$(basename app_wiring/*_shell_bridge)"
UPDATE_FIXTURES=1 cargo test --quiet -p "$bridge" --test flutter_fixtures >/dev/null
# <<< shell:flutter

# This script and its recipe go last: a run that fails before here can
# be run again.
rewrite justfile 's/\n# >>> sample.*?# <<< sample\n//s'
rm -f xtask/remove_sample.sh

cat <<DONE
The sample is removed. Next:
  - your first model in app_core/src/domain/, beside app_model.rs (the
    app's own: its app_started is where the start's work goes); list it
    in app_core/src/api/mod.rs
  - its migration: cargo xtask draft-migration
  - its views in app_core/src/views/, the screens in the shells
  - each shell's typed layer again: its recipe, before its next build
DONE
