import OSLog
import SwiftUI

@main
struct MyAppApp: App {
    @State private var core = CoreLaunch()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            switch core.start {
            case .opening:
                Color.clear
            case .started(let client):
                RootScreen()
                    .environment(client)
                    .task { client.start() }
                    .overlay(alignment: .top) {
                        if let message = client.unhandled {
                            Text(message)
                                .font(Theme.Text.caption)
                                .foregroundStyle(client.theme.refusal)
                                .padding(client.theme.screen)
                        }
                    }
                    .onChange(of: scenePhase) { _, phase in
                        switch phase {
                        case .active: client.resume()
                        case .background: client.background()
                        default: break
                        }
                    }
            case .notStarted(let failure):
                StartFailedScreen(
                    failure: failure, notSetAside: core.notSetAside, tryAgain: core.tryAgain,
                    startFresh: core.startFresh)
            }
        }
    }
}

/// Whether the core started: opening until its state is loaded.
enum CoreStart {
    case opening
    case started(CoreClient)
    /// Why not, as the open's answer or the platform said it.
    case notStarted(StartFailure)
}

/// The Rust core over the app's database in Application Support, opened
/// off the main actor – again when the start-failed screen asks – and,
/// once started, never let go: the runtime's free does not write what is
/// pending – leaving the foreground does (`CoreClient.background()`, on the
/// scene phase) –, and the process ends without one.
@Observable
@MainActor
final class CoreLaunch {
    private(set) var start = CoreStart.opening
    /// Why "Start fresh" did not set the state aside; none before it was
    /// asked.
    private(set) var notSetAside: NotSetAsideShown?
    /// Whether an open or a set aside is under way: a second tap waits for
    /// it, it does nothing.
    private var busy = true
    /// What opens the core and what sets its state aside: the app's
    /// database (`init()`), or a test's stand-ins.
    private let openCore: () async -> CoreStart
    private let setStateAside: () async -> NotSetAsideShown?

    /// The core on the app's database in Application Support.
    convenience init() {
        self.init(open: { await CoreLaunch.open() }, setAside: { await CoreLaunch.setAside() })
    }

    /// The core opened by `open` at once, and again by "Try again" and once
    /// "Start fresh"'s `setAside` set the state aside – one at a time.
    init(open: @escaping () async -> CoreStart, setAside: @escaping () async -> NotSetAsideShown?) {
        openCore = open
        setStateAside = setAside
        Task {
            start = await openCore()
            busy = false
        }
    }

    /// Opens again: what the start-failed screen's "Try again" does, and
    /// what follows a state set aside. Nothing while an open or a set aside
    /// is under way.
    func tryAgain() {
        guard !busy else { return }
        busy = true
        openAgain()
    }

    /// Sets the state aside – the database and the files beside it renamed,
    /// nothing deleted, off the main actor – and opens again on an empty
    /// one: the start-failed screen's "Start fresh", once the user confirmed
    /// it. Where no state lies, the next open starts empty all the same; any
    /// other refusal is shown on the screen, and after a refused rename
    /// "Start fresh" is no longer offered: the files the text names may lie
    /// under their new names. Nothing while an open or a set aside is under
    /// way.
    func startFresh() {
        guard !busy else { return }
        busy = true
        Task {
            switch await setStateAside() {
            case nil:
                openAgain()
            case let shown?:
                notSetAside = shown
                busy = false
            }
        }
    }

    private func openAgain() {
        start = .opening
        notSetAside = nil
        Task {
            start = await openCore()
            busy = false
        }
    }

    /// The state set aside off the main actor; `nil` once it lies aside or
    /// there was none, else why not (logged).
    private nonisolated static func setAside() async -> NotSetAsideShown? {
        await Task.detached { () -> NotSetAsideShown? in
            do {
                _ = try AmbossShellRuntime.setAside(dbPath: try databasePath())
                return nil
            } catch let refused as NotSetAside where refused.kind == .noState {
                return nil
            } catch let refused as NotSetAside {
                Logger(subsystem: "app.myapp", category: "app").error(
                    "The state was not set aside: \(refused.reason, privacy: .public)")
                return NotSetAsideShown(reason: refused.reason, mayStartFresh: refused.kind != .notRenamed)
            } catch {
                Logger(subsystem: "app.myapp", category: "app").error(
                    "The state was not set aside: \(error, privacy: .public)")
                return NotSetAsideShown(reason: "\(error)", mayStartFresh: true)
            }
        }.value
    }

    private static let logger = Logger(subsystem: "app.myapp", category: "app")

    /// The app's database: in Application Support, created when missing.
    private nonisolated static func databasePath() throws -> String {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return support.appending(path: "myapp.db", directoryHint: .notDirectory).path(percentEncoded: false)
    }

    private static func open() async -> CoreStart {
        do {
            return await open(database: try databasePath())
        } catch {
            return notStarted(.notMade("\(error)"))
        }
    }

    /// The core on `database`, started – opened naming the views of the
    /// first screen (`RootScreen.views`), which start from the open's
    /// answer –, or why it could not open (logged), which the app says.
    static func open(database: String) async -> CoreStart {
        do {
            let named = RootScreen.views
            let opening = try await AmbossShellRuntime.open(
                message: Data(ShellOpen.message(open: Open(dbPath: database))),
                views: Data(ShellOpen.views(views: named)))
            let answer = try OpenAnswer([UInt8](opening.answer))
            switch (opening, answer.outcome) {
            case (.opened(let runtime, _), .opened(let views)):
                return .started(
                    try CoreClient(runtime: runtime, constants: answer.constants, opened: Array(zip(named, views))))
            case (_, .failed(_, let message, let reason, let mayOpenAgain)):
                return notStarted(
                    StartFailure(
                        reason: reason, mayOpenAgain: mayOpenAgain, message: message, constants: answer.constants))
            case (.failed, .opened):
                return notStarted(
                    StartFailure(
                        reason: nil, mayOpenAgain: false, message: "a failed open answered as opened",
                        constants: answer.constants))
            }
        } catch ShellFailure.notMade(let reason) {
            return notStarted(.notMade(reason))
        } catch {
            return notStarted(.notMade("\(error)"))
        }
    }

    private static func notStarted(_ failure: StartFailure) -> CoreStart {
        logger.error("The core could not start: \(failure.message, privacy: .public)")
        return .notStarted(failure)
    }
}
