import Foundation
import Observation
import os

/// The screens' hold on the Rust core: the app's constants and the first
/// views the open was answered with, events out (`emit`), the views
/// pulled back when the core tells them stale (`view`). No rule lives here:
/// what an event means is the core's, its bytes the typed layer's.
@Observable
@MainActor
final class CoreClient {
    /// A failure no domain code handled, shown in development builds: a bug
    /// to fix with a failure path in the core.
    private(set) var unhandled: String?
    /// The app's constants, as the open's answer handed them.
    let constants: AppConstants

    @ObservationIgnored private let transport: any ShellTransport
    @ObservationIgnored private let backgroundTime: any BackgroundTime
    /// Every view pulled so far, by its kind and its arguments. A view is
    /// the app's for the process: the same one asked again is the same.
    @ObservationIgnored private var views: [ViewKey: any Stale] = [:]
    /// The views the open's answer holds and no screen asked for yet: where
    /// each starts. A stale notice of its kind drops one – its view then
    /// pulls at once.
    @ObservationIgnored private var opened: [ViewKey: OpenedView]

    /// The client over `transport`: the app's `constants`, the views
    /// `opened` – each named at the open, as answered – to start from, the
    /// views of each kind `stale` names marked stale, each failure
    /// `unhandled` tells shown, the app kept running by `backgroundTime`
    /// while it writes on the way out.
    init(
        transport: any ShellTransport, constants: AppConstants, opened: [(OpenView, OpenedView)] = [],
        stale: AsyncStream<UInt16>, unhandled: AsyncStream<String>,
        backgroundTime: any BackgroundTime = UIKitBackgroundTime()
    ) {
        self.transport = transport
        self.constants = constants
        self.opened = Dictionary(
            opened.map { named, answered in (ViewKey(kind: named.kind, args: Data(named.args)), answered) },
            uniquingKeysWith: { first, _ in first })
        self.backgroundTime = backgroundTime
        Task { [weak self] in
            for await kind in stale { self?.markStale(kind) }
        }
        Task { [weak self] in
            for await message in unhandled { self?.show(unhandled: message) }
        }
    }

    /// The client over the native runtime, opened with the app's
    /// `constants` and the views `opened`, listening to its notices before
    /// the start or a command steps it.
    convenience init(
        runtime: AmbossShellRuntime, constants: AppConstants, opened: [(OpenView, OpenedView)]
    ) throws(ShellFailure) {
        let notices = try runtime.listen()
        self.init(
            transport: runtime, constants: constants, opened: opened, stale: notices.stale,
            unhandled: notices.unhandled)
    }

    /// The view of `kind` (`ViewKind`'s value) with the bytes of its
    /// arguments `args`, read by `read` from its bytes: started from the
    /// open's answer where it holds the view, else pulled now; again on each
    /// stale notice of its kind; `initial` until the first pull lands.
    func view<Value: Sendable>(
        _ kind: UInt16, _ initial: Value, args: Data = Data(),
        read: @escaping @Sendable (Data) throws -> Value
    ) -> PulledView<Value> {
        let key = ViewKey(kind: kind, args: args)
        if let known = views[key] as? PulledView<Value> { return known }
        if let answered = opened.removeValue(forKey: key), let started = Self.started(answered, read: read) {
            let view = PulledView(
                "\(kind)", started.value, digest: started.digest, kind: kind, args: args, transport: transport,
                read: read)
            views[key] = view
            return view
        }
        let view = PulledView("\(kind)", initial, kind: kind, args: args, transport: transport, read: read)
        views[key] = view
        view.markDirty()
        return view
    }

    /// Emits `event` (an `EventMessage`, written by the typed layer) and
    /// returns once the core made its command's change.
    /// - Throws: `CoreError.refused` with the phrase to show when the
    ///   event was refused.
    func emit(_ event: [UInt8]) async throws(CoreError) {
        do throws(ShellFailure) {
            try await transport.emit(Data(event))
        } catch {
            throw CoreError(error)
        }
    }

    // MARK: Lifecycle

    /// Reports the app's start, once: when the UI can take the start's work.
    func start() {
        do throws(ShellFailure) { try transport.start() } catch { show(unhandled: "start: \(CoreError(error))") }
    }

    /// The app came back to the foreground.
    func resume() {
        do throws(ShellFailure) { try transport.resume() } catch { show(unhandled: "resume: \(CoreError(error))") }
    }

    /// The app leaves the foreground: everything pending is written while
    /// the OS's background time is held – taken before this returns, so
    /// the app is not suspended before the write began, and released when
    /// the core answered, failed or not (or when the OS takes it back).
    /// The task ends with the answer.
    @discardableResult
    func background() -> Task<Void, Never> {
        let hold = backgroundTime.hold("myapp.background")
        return Task {
            defer { hold.release() }
            do throws(ShellFailure) {
                try await transport.background()
            } catch {
                show(unhandled: "background: \(CoreError(error))")
            }
        }
    }

    /// The value and the digest `answered` starts its view at; `nil`
    /// (logged) for bytes `read` refuses or a digest that is none – the view
    /// then pulls. A value that is itself `nil` is a value.
    private static func started<Value>(
        _ answered: OpenedView, read: (Data) throws -> Value
    ) -> (value: Value, digest: ViewDigest)? {
        guard let digest = ViewDigest(bytes: answered.digest) else {
            logger.error("the open's \(answered.kind) view has a digest of \(answered.digest.count) bytes")
            return nil
        }
        do {
            return (try read(Data(answered.bytes)), digest)
        } catch {
            logger.error("the open's \(answered.kind) view is unreadable: \(error, privacy: .public)")
            return nil
        }
    }

    private static let logger = Logger(subsystem: "app.myapp", category: "views")

    private func markStale(_ kind: UInt16) {
        opened = opened.filter { key, _ in key.kind != kind }
        for (key, view) in views where key.kind == kind { view.markDirty() }
    }

    private func show(unhandled message: String) {
        Logger(subsystem: "app.myapp", category: "core").error("\(message, privacy: .public)")
        #if DEBUG
            unhandled = message
        #endif
    }
}

/// How a call to the core ended when it did not answer, read by the typed
/// layer.
nonisolated enum CoreError: Error, Equatable, CustomStringConvertible {
    /// An event the core refused for a reason the user can answer: the
    /// phrase to show where they acted (`phrase.text`).
    case refused(TextPhrase)
    /// Anything else the core answered a call with: a bug, or the outside
    /// failing (the store) – its error, and the core's text of it, which a
    /// log shows.
    case failed(ProcessingError, message: String)
    /// A call the transport did not make – a panic in the core, an input
    /// missing –, and why.
    case notMade(reason: String)
    /// An answer the typed layer could not read: bytes of another build.
    case unreadable(reason: String)

    init(_ failure: ShellFailure) {
        do {
            switch failure {
            case .refused(let phrase): self = .refused(try PhraseMessage([UInt8](phrase)).phrase)
            case .failed(let error):
                let read = try ErrorMessage([UInt8](error))
                self = .failed(read.error, message: read.message)
            case .notMade(let reason): self = .notMade(reason: reason)
            }
        } catch {
            self = .unreadable(reason: "\(failure): \(error)")
        }
    }

    /// What a log shows of it: the core's text of a failure, never its
    /// value.
    var description: String {
        switch self {
        case .refused(let phrase): "refused: \(phrase)"
        case .failed(_, let message): message
        case .notMade(let reason): "not made: \(reason)"
        case .unreadable(let reason): "unreadable: \(reason)"
        }
    }
}

/// A view as the client keeps it: its kind and the bytes of its arguments.
private struct ViewKey: Hashable {
    let kind: UInt16
    let args: Data
}

/// A view a stale notice marks, whatever its value.
@MainActor
private protocol Stale {
    func markDirty()
}

extension PulledView: Stale {}
