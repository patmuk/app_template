/// The schema's typed layer (`app.swift` beside flatc's `app_generated.swift`,
/// module `MyAppCore`, a target of its own so its types stay nonisolated) and
/// Amboss's transport (`AmbossShell`: `AmbossShellRuntime`, `ShellTransport`,
/// `PulledView`): visible in every file of the app.
@_exported import AmbossShell
@_exported import MyAppCore
