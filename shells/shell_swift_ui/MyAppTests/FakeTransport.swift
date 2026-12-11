import Foundation
import Synchronization

@testable import MyApp

/// The core's stand-in behind the transport: answers each event at once –
/// refused with the phrase `refuse(with:)` set –, each view of a kind
/// `setView` set with its bytes, and every other view as one byte, its pulls
/// counted; its notices sent by the test. Its `background` answers at once,
/// or – once `holdBackground()` – when the test answers it.
final class FakeTransport: ShellTransport {
    private struct Held {
        var views: [UInt16: (bytes: Data, version: UInt64)] = [:]
        var refusal: Data?
        var emitted: [Data] = []
        var pulls: [UInt16: Int] = [:]
        var calls: [String] = []
        var holdsBackground = false
        var backgroundFailure: ShellFailure?
        var backgroundAnswer: CheckedContinuation<Void, Never>?
    }

    let stale: AsyncStream<UInt16>
    let unhandled: AsyncStream<String>
    private let staleIn: AsyncStream<UInt16>.Continuation
    private let unhandledIn: AsyncStream<String>.Continuation
    private let held = Mutex(Held())

    init() {
        let stale = AsyncStream<UInt16>.makeStream()
        let unhandled = AsyncStream<String>.makeStream()
        self.stale = stale.stream
        staleIn = stale.continuation
        self.unhandled = unhandled.stream
        unhandledIn = unhandled.continuation
    }

    /// A client over this transport, as the app makes one: the test's
    /// constants, the views `opened` as an open's answer holds them, its
    /// background time `backgroundTime`'s.
    @MainActor
    func client(
        opened: [(OpenView, OpenedView)] = [], backgroundTime: FakeBackgroundTime = FakeBackgroundTime()
    ) -> CoreClient {
        CoreClient(
            transport: self, constants: testConstants, opened: opened, stale: stale, unhandled: unhandled,
            backgroundTime: backgroundTime)
    }

    /// Each `background` from now on waits until `answerBackground`, failing
    /// with `failure` if one is given.
    func holdBackground(failing failure: ShellFailure? = nil) {
        held.withLock {
            $0.holdsBackground = true
            $0.backgroundFailure = failure
        }
    }

    /// Whether a `background` waits for its answer.
    var backgroundWaits: Bool { held.withLock { $0.backgroundAnswer != nil } }

    /// Answers the `background` that waits.
    func answerBackground() { held.withLock { $0.backgroundAnswer.take() }?.resume() }

    /// The bytes the view of `kind` holds from now on.
    func setView(_ kind: UInt16, _ bytes: Data) {
        held.withLock { $0.views[kind] = (bytes, ($0.views[kind]?.version ?? 0) + 1) }
    }

    /// The `PhraseMessage` each event is refused with from now on; `nil`: none is.
    func refuse(with phrase: Data?) { held.withLock { $0.refusal = phrase } }

    /// Tells the views of `kind` stale.
    func tellStale(_ kind: UInt16) { staleIn.yield(kind) }

    /// Tells a failure no domain code handled.
    func tellUnhandled(_ message: String) { unhandledIn.yield(message) }

    var emitted: [Data] { held.withLock { $0.emitted } }
    var calls: [String] { held.withLock { $0.calls } }
    func pulls(of kind: UInt16) -> Int { held.withLock { $0.pulls[kind] ?? 0 } }

    func start() throws(ShellFailure) { held.withLock { $0.calls.append("start") } }
    func resume() throws(ShellFailure) { held.withLock { $0.calls.append("resume") } }
    func background() async throws(ShellFailure) {
        let (holds, failure) = held.withLock {
            $0.calls.append("background")
            return ($0.holdsBackground, $0.backgroundFailure)
        }
        guard holds else { return }
        await withCheckedContinuation { answer in held.withLock { $0.backgroundAnswer = answer } }
        if let failure { throw failure }
    }

    func emit(_ event: Data) async throws(ShellFailure) {
        let refusal = held.withLock {
            $0.emitted.append(event)
            return $0.refusal
        }
        if let refusal { throw .refused(phrase: refusal) }
    }

    func pull(_ kind: UInt16, args: Data, held digest: ViewDigest?) async throws(ShellFailure) -> ViewBytes? {
        let (view, count) = held.withLock {
            $0.pulls[kind, default: 0] += 1
            return ($0.views[kind], $0.pulls[kind, default: 0])
        }
        guard let view else {
            return ViewBytes(bytes: Data([UInt8(truncatingIfNeeded: count)]), digest: ViewDigest(high: 1, low: 0))
        }
        let current = ViewDigest(high: UInt64(kind), low: view.version)
        return digest == current ? nil : ViewBytes(bytes: view.bytes, digest: current)
    }

    func query(_ query: Data) async throws(ShellFailure) -> Data { Data() }
}

/// The app's constants as the tests stand them in: the core's own come with
/// an open's answer.
let testConstants = AppConstants(
    appName: "Test",
    palette: Palette(refusal: Swatch(red: 1, green: 2, blue: 3), seed: Swatch(red: 4, green: 5, blue: 6)),
    screenSpacing: 16)

/// The OS's background time as a log: each hold taken and released, by name.
@MainActor
final class FakeBackgroundTime: BackgroundTime {
    private(set) var log: [String] = []

    func hold(_ name: String) -> any BackgroundHold {
        log.append("held \(name)")
        return Hold(name, in: self)
    }

    private final class Hold: BackgroundHold {
        private let name: String
        private weak var time: FakeBackgroundTime?
        private var released = false

        init(_ name: String, in time: FakeBackgroundTime) {
            self.name = name
            self.time = time
        }

        func release() {
            guard !released else { return }
            released = true
            time?.log.append("released \(name)")
        }
    }
}
