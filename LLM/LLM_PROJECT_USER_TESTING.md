# LLM_PROJECT_USER_TESTING.md — MyApp

What a device test round needs of this app; how a round runs is the
general rules' `LLM_GENERAL/LLM_USER_TESTING.md`.

## Devices

None yet: the test devices, with how each is listed (`adb devices`,
`idevice_id -l`, `xcrun simctl list devices booted`).

## Build and install

<!-- >>> shell:swift_ui -->
- `just run-device` (the iPhone), `just run-ios` (the simulator)
<!-- <<< shell:swift_ui -->
<!-- >>> shell:kotlin -->
- `just run-android` (Android)
<!-- <<< shell:kotlin -->
<!-- >>> shell:flutter -->
- `just flutter-gen`, then `flutter run` in `shells/shell_flutter`
<!-- <<< shell:flutter -->

## Captures

None yet: the capture command per device and where a round's files go
(a directory that survives the session, outside every workspace).

## What to watch

None yet: the log lines worth a timeline entry.
