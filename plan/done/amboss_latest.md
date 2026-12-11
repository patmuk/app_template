# The template on Amboss's newest stack

Status 2026-12-08: **done – on Amboss `pzpkvvzy` from GitHub (`main`,
`c3a4adc8`), the `git` lines back in use; the Rust suites, clippy and
the Flutter shell green.** The Swift and Kotlin shells' rows not run
(below, Plan); they stand under "to be tested" in `./todo.md` (native
shells builds).

## Current state

- Built against before: Amboss from GitHub, `version = "1.0.0"`,
  `Cargo.lock` at `ca0989b3` – Amboss `lkprkxzv`, its `main` ("every
  crate takes the workspace's version").
- The newest Amboss: the `deepen-modules` workspace of the Amboss
  repository (`~/code/own/deepen-modules/amboss`), `pzpkvvzy`, 21
  commits above `lkprkxzv`, not on GitHub. They change the capabilities
  `secret_store`, `secure_hardware`, `crypto` and `nearby` (an app's
  phones-only identity; contract changes: `NearbyEvent::Frame(NearbyFrame
  { bytes, reply_to })`, a `Locked` variant in `SecureHardwareError`,
  `CryptoEffectsError`, `SecretStoreError`), `clock`
  (`MockClock::standing`, added), the README and the app patterns. The
  template takes `clock` and `persistence` only; nothing its shells take
  natively (`runtime/shell_ffi`'s Swift package and Android library, the
  two capabilities' native code) changed.
- Workspace `amboss-latest`, `~/code/own/deepen-modules/app_template-amboss-latest`,
  from `main` – beside that checkout, so the path lines' `../amboss` is
  it. The earlier `deepen-modules` workspace of this repository is
  forgotten; its directory `~/code/own/deepen-modules/app_template` is
  still there (an older tree with a `target/`).
- Against the newest Amboss: `cargo check --workspace --all-targets`
  clean, nothing to adapt. `Cargo.lock`: the Amboss crates without a
  source; `argon2`, `base64ct`, `blake2` added (the crypto crate's, not
  built here).
- Mechanical: the dependency lines only. No decision needed.

## Plan

- [x] `chore(tooling)`: the path lines in use (`vmktnmox`).
- [x] verify: `cargo test --workspace` (70 passed, 1 ignored), `cargo
  clippy --workspace --all-targets -- -D warnings` clean, `just ws
  flutter-test` (the bridge's 18 tests and clippy, `dart analyze
  --fatal-infos` no issues, `flutter test` 47 passed).
- `just ws swift-test`, `just ws kotlin-test`: not run – no input of
  theirs changed (see above); due at the next change of a shell or of
  `runtime/shell_ffi`.
- [x] Amboss's stack on GitHub (2026-12-08, `main` at `c3a4adc8`):
  `chore(tooling)`, the `git` lines back (`msmkmrpk`, the swap of
  `vmktnmox` undone). The lock named the Amboss crates without a source,
  so `cargo update -p amboss_core` matched no package; `cargo fetch`
  added their sources, every Amboss crate at `c3a4adc8`, no other
  version moved. Verified on a cold build: `cargo test --workspace` (70
  passed, 1 ignored), clippy clean, `just ws flutter-test` (`dart
  analyze` no issues, `flutter test` 47 passed).
