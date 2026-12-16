# app_template

A template for an app built on
[Amboss](https://github.com/dr-mukherjees-smithery/amboss): the logic
once, in pure Rust; thin shells per platform (SwiftUI for iOS and the
Mac, Kotlin + Compose for Android, Flutter for both phones). It holds what such apps share — the
toolchain, the build recipes, the layout, the rules for LLM coding
agents — under the placeholder name `MyApp`.

Status: a sample app builds on it — a todo list in the CLI, on iPhone
and Mac, on Android, and in Flutter — to look at and then replace with your own or
remove (`just remove-sample`). `init` asks which shells your app keeps.

## Get started

1. Copy the files into a new folder — the files, not the history
   (no `.git`, no `.jj`).
2. Have the two siblings beside it, or name where they are in step 3:

   ```
   <folder>/
     amboss/        https://github.com/dr-mukherjees-smithery/amboss
     llm_rules/     https://github.com/patmuk/llm_rules
     <your app>/
   ```

3. In the copy:

   ```sh
   just init          # or: bash xtask/init.sh
   ```

4. Start the app's own history: `jj git init --colocate`.
5. Look at the sample app, then replace it with yours or remove it:
   `just remove-sample`.

### What `init` asks

| Question                  | Flag             | Default            |
|---------------------------|------------------|--------------------|
| the name of crates and files | `--name`      | —                  |
| the name in Xcode and Swift  | `--display-name` | the name in CamelCase |
| the bundle id             | `--bundle-id`    | `app.<name>`       |
| the author                | `--author`       | —                  |
| the Amboss checkout       | `--amboss`       | `../amboss`        |
| the llm_rules checkout    | `--rules`        | `../llm_rules`     |
| the app's licence (SPDX)  | `--licence`      | `MIT`              |
| the shells it keeps       | `--shells`       | `swift_ui,kotlin,flutter` |

`github` instead of a folder takes Amboss as a cargo `git` dependency
and points the agents at the rules' online copy. With every flag given
it asks nothing.

It then replaces `myapp`, `MyApp` and `app.myapp` in every file and file
name, removes the shells not kept, writes the licence (the text for
MIT only), empties `plan/` and
`todo.md`, writes a README stub, and removes itself, its test and its
two recipes. It makes no commit.

## Layout

```
app_core/                 the domain: pure, no IO, no async
  src/domain/             the models (app_model.rs: the app's own)
  src/views/              what the shells show
  presentation/           the app's constants, its shell functions
app_wiring/               the runtime's configuration, migrations,
  myapp_shell_bridge/     texts, the bridge every shell links (bytes)
shells/
  shell_swift_ui/         the iOS and Mac app
  shell_kotlin/           the Android app
  shell_flutter/          the Flutter app (iOS, Android): dart:ffi on
                          the bridge, which its build hook builds
  shell_cli/              a REPL on the real core, a store in memory
  rust_shell_client/      the CLI's and the tests' hold on the core
tests/shell_integration_tests/   scenarios against the real core
xtask/                    i18n, schema, draft-migration, render-icon,
                          init.sh, remove_sample.sh, remove_shell.sh
assets/icon/              the app icon's and the launch screens' sources
nix/                      each platform's toolchain, a file each
plan/, todo.md            todos, decisions, finished work
LLM/, AGENTS.md           the rules for LLM agents
flake.nix, justfile       the toolchain, the recipes
```

The Flutter app's id is the native apps' bundle id with `.flutter`
(`app.myapp.flutter`, from the `--bundle-id`): it installs beside the
SwiftUI or the Compose app on one phone. An app that keeps Flutter
alone gives it the bundle id itself.

## The open, the constants, the shell functions

- A shell opens the core naming the views its first screen shows; the
  answer holds the app's constants and those views, so the screen shows
  at once. A failed open answers with the constants and the error's
  text, which the start-failed screen shows.
- The start-failed screen (every shell; the CLI prints it) tells what
  to do by why the open failed: free space, restart or check the
  permissions, update the app, report a bug with the error's text
  ("Copy error"), or – for data that does not load – "Start fresh",
  which, once confirmed, sets the old data aside (renamed beside it,
  never deleted) and opens on an empty state. "Try again" shows only
  where opening again may work.
- The constants (`app_core/presentation/src/constants.rs`,
  `#[amboss::shell_start]`) are what every shell's theme takes from the
  core: the palette, the screen's spacing, the app's name.
- A shell function (`#[amboss::shell_fn]`, in a sub-crate of the core
  that holds no model) is a pure function of the core a shell calls
  synchronously, without the runtime: a rule a screen asks while the
  user types.

The mechanisms: Amboss's README ("Structs inline", "Shell functions")
and `amboss_shell_ffi`'s ("The open's answer", "The synchronous call").
<!-- >>> sample -->
The sample's title rule is a shell function: each shell's todo screen
asks it as the user types, and its model checks with it.
<!-- <<< sample -->

<!-- >>> remove-shell -->
## Choosing the shells

`init --shells kotlin` keeps the Compose shell alone; `just remove-shell
flutter` removes one later. Either takes the shell with all that only it
needs: its folder, its recipes, its parts of `LLM/`, its part of `xtask`
and the bridge's tests, its toolchain (the file in `nix/`, its lines in
`flake.nix`, the inputs in `flake.lock`). The CLI stays, and so does the
last of the three: with one left, the script and its marks go too.

The marks name the shells a part is for: a block between
`>>> shell:swift_ui,flutter` and `<<< …`, or a line ending in
`shell:kotlin`. It goes when none of them is left (`,`), or when one is
missing (`+`). A new part that only some shells need takes a mark.
<!-- <<< remove-shell -->

## The sample app

One list of todos: add one, mark it done or open again, rename it,
delete it, clear the done ones; each shows when it was added, the list
how many are open. It shows the whole way through an Amboss app once: a
model with a validating constructor and typed refusals, ordered
commands, a view, its migration, the texts in English and German (per
language the core's phrases and the shells' own texts, a file each), the
bridge, a screen per shell, and the tests at each seam.

Its files carry `todo` in their names. `just remove-sample` removes
them, rewrites the files that list them to their empty forms, keeps the
general wiring (the app model, the runtime, the bridge, the shells'
clients and themes) and the layout's folders, and removes itself.
Everything still builds; the script says what comes next.

## The toolchain

`nix develop` (or direnv, `.envrc`) gives Rust at the pinned version, the
Android SDK and the tools the recipes call (flatc among them, which writes
the schema's readers for the Swift and the Dart shell); Xcode is the
machine's.
`just` lists the recipes.

The ones to know: `just test` (the Rust tests), `just xcframework` and
`just android` (the bridge and the schema's typed layer for each shell,
before its first build), `just flutter-gen` (the Flutter shell's typed
layer and texts; its build hook builds the bridge), `just flutter-test`,
`just init`, `just remove-sample`, `just remove-shell`, `just test-init` (the template's own
test). `cargo xtask draft-migration` drafts a model's migration.

<!-- >>> shell:swift_ui,kotlin -->
The native apps' version is `[workspace.package] version` in `Cargo.toml`,
written there alone.
<!-- >>> shell:swift_ui -->
`just xcframework`, and every recipe that builds the iOS or Mac app, writes
it for Xcode into `target/bridge/apple/Version.xcconfig` (build output),
which `shells/MinimumOS.xcconfig` includes; the Xcode project sets no
`MARKETING_VERSION` of its own.
<!-- <<< shell:swift_ui -->
Gradle reads it from `Cargo.toml` (`versionName`). <!-- shell:kotlin -->
<!-- <<< shell:swift_ui,kotlin -->

To update the pinned nixpkgs: change the revision in `flake.nix` and run
`nix flake update`; android-nixpkgs follows it.

## The app icon and the launch screens

The template's icon and launch screens are a placeholder: a ring and a
dot, grey on grey. An app replaces the design sources in `assets/icon/`
and reruns the tool:

- `app_icon.svg` – the icon. Its transformed `<g>` is the mark (the
  background rect is not read); each `<g id="…">` in it is one layer of
  the icon, the later ones in front, every shape in the mark's colour
  `#AEAEB2` (stroked circles, lines and paths, or filled paths; absolute
  `M L Q T A Z`). The backgrounds and the mark's colours per appearance
  are the script's (`MARK: - Colours`).
- `splash.svg` – the launch screens, 240 × 320 points: the first `<rect>`
  is the background, the `<g>` the mark (keep it alike with
  `app_icon.svg`), `<text>`s – none in the template – a tagline, outlined
  by the tool (a launch screen cannot read the app's texts).
- `mark.svg` – the in-app mark's design source.

Then, from the repository's root (needs Xcode 26+):

```sh
cargo xtask render-icon [previewDir]
```

It runs `xtask/icon/make_icon.swift`, which writes – all generated, change
the SVGs or the script, never the output:

- `assets/icon/for_web/AppIcon-light.svg`, `AppIcon-dark.svg`: flat,
  one file per appearance, plain strokes, clipped to the iOS icon shape,
  for the web projects;
<!-- >>> shell:swift_ui -->
- `shells/shell_swift_ui/MyApp/AppIcon.icon`, the Icon Composer document
  (each layer one SVG per appearance, strokes as filled outlines – Apple's
  renderers fill re-coloured strokes), and with `previewDir` every
  rendition of it there; in `MyApp/Assets.xcassets` the colour
  `LaunchBackground` and the image `LaunchMark`, which
  `Support/Info.plist`'s `UILaunchScreen` names;
<!-- <<< shell:swift_ui -->
<!-- >>> shell:kotlin -->
- in `shells/shell_kotlin/app/src/main/res/`: `values/splash_colors.xml`
  and `drawable/splash_mark.xml` (the mark inside the 192 dp circle the
  system's splash keeps), and with a tagline `drawable/splash_tagline.xml`
  – Android 12 and later show it from a `values-v31/themes.xml` that
  names it as `android:windowSplashScreenBrandingImage` (see
  `values/themes.xml`, the theme `Theme.App.Starting` on the launcher
  activity, `installSplashScreen()` in `MainActivity`);
<!-- <<< shell:kotlin -->

Opening the icon document in Icon Composer to try a change is fine; carry
the change back into the SVG or the script.

## Rules for LLM agents

`AGENTS.md` imports the general rules from the `llm_rules` checkout,
the rules of an Amboss app from the `amboss` checkout, and this
project's own from `LLM/`. Claude Code reads `AGENTS.md` when no
`CLAUDE.md` exists; allow the import of the sibling folder when it asks.

## Licence

[MIT](LICENSE) for the template. An app made from it takes the licence
`init` is told. Amboss is under the MPL-2.0.
