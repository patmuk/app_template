import Foundation
import Testing

@testable import MyApp

/// The client against a stand-in of the core's transport, its views read
/// as one byte: pulled at once and on their kind's notice, one per kind and
/// arguments; the lifecycle and the failures no domain code handled.
@MainActor
struct CoreClientTests {
    /// Two kinds of view the stand-in has.
    private let counter: UInt16 = 7
    private let other: UInt16 = 8

    // Scenario: a view the screen asks for is pulled at once; a stale
    // notice of its kind pulls it again, one of another kind does not.
    @Test func aViewIsPulledAtOnceAndAgainOnItsStaleNotice() async {
        let core = FakeTransport()
        let client = core.client()

        let view = client.view(counter, UInt8(0)) { $0.first ?? 0 }
        #expect(await view.current() == 1)
        core.tellStale(other)
        core.tellStale(counter)

        #expect(await view.first { $0 == 2 } == 2)
        #expect(core.pulls(of: counter) == 2)
    }

    // Scenario: a view named at the open starts from the bytes its answer
    // holds, without a pull; its kind's stale notice pulls it.
    @Test func aViewNamedAtTheOpenStartsFromItsAnswer() async {
        let core = FakeTransport()
        let named = OpenView(kind: counter, args: [])
        let answered = OpenedView(kind: counter, bytes: [9], digest: [UInt8](repeating: 7, count: 16))
        let client = core.client(opened: [(named, answered)])

        let view = client.view(counter, UInt8(0)) { $0.first ?? 0 }
        #expect(view.value == 9)
        for _ in 0..<100 { await Task.yield() }
        #expect(core.pulls(of: counter) == 0)
        core.tellStale(counter)

        #expect(await view.first { $0 == 1 } == 1)
        #expect(core.pulls(of: counter) == 1)
    }

    // Scenario: a view whose value may be none is named at the open, and
    // its answer reads as none: the view starts at none – not at its
    // initial value – without a pull.
    @Test func aViewAnsweredNoneStartsAtNone() async {
        let core = FakeTransport()
        let named = OpenView(kind: counter, args: [])
        let answered = OpenedView(kind: counter, bytes: [0], digest: [UInt8](repeating: 7, count: 16))
        let client = core.client(opened: [(named, answered)])

        let view = client.view(counter, UInt8?(5)) { bytes in bytes.first.flatMap { $0 == 0 ? nil : $0 } }

        #expect(view.value == nil)
        for _ in 0..<100 { await Task.yield() }
        #expect(core.pulls(of: counter) == 0)
    }

    // Scenario: a stale notice of a view's kind comes before a screen asks
    // for the view named at the open: its answer is stale, so the view is
    // pulled at once.
    @Test func aStaleNoticeBeforeTheViewIsAskedDropsItsAnswer() async {
        let core = FakeTransport()
        let named = OpenView(kind: counter, args: [])
        let answered = OpenedView(kind: counter, bytes: [9], digest: [UInt8](repeating: 7, count: 16))
        let client = core.client(opened: [(named, answered)])
        core.tellStale(counter)
        for _ in 0..<1_000 { await Task.yield() }

        let view = client.view(counter, UInt8(0)) { $0.first ?? 0 }

        #expect(await view.current() == 1)
        #expect(core.pulls(of: counter) == 1)
    }

    // Scenario: the same view asked twice is the same view; its arguments
    // tell two views of one kind apart.
    @Test func aViewIsOnePerKindAndArguments() {
        let client = FakeTransport().client()

        let view = client.view(counter, UInt8(0)) { $0.first ?? 0 }

        #expect(client.view(counter, UInt8(0)) { $0.first ?? 0 } === view)
        #expect(client.view(counter, UInt8(0), args: Data([5])) { $0.first ?? 0 } !== view)
    }

    // Scenario: a failure no domain code handled is shown in development
    // builds, which the tests are.
    @Test func anUnhandledFailureIsShown() async {
        let core = FakeTransport()
        let client = core.client()

        core.tellUnhandled("a bug")
        for _ in 0..<1_000 where client.unhandled == nil { await Task.yield() }

        #expect(client.unhandled == "a bug")
    }

    // Scenario: the lifecycle the app reports reaches the core in order.
    @Test func theLifecycleReachesTheCore() async {
        let core = FakeTransport()
        let client = core.client()

        client.start()
        client.resume()
        await client.background().value

        #expect(core.calls == ["start", "resume", "background"])
    }

    // Scenario: the app leaves the foreground – the OS's background time is
    // held before the call returns and released only once the core
    // answered that everything is written.
    @Test func theBackgroundTimeIsHeldUntilTheCoreAnswers() async {
        let core = FakeTransport()
        let time = FakeBackgroundTime()
        let client = core.client(backgroundTime: time)
        core.holdBackground()

        let written = client.background()
        #expect(time.log == ["held myapp.background"])
        for _ in 0..<1_000 where !core.backgroundWaits { await Task.yield() }
        #expect(core.backgroundWaits)
        #expect(time.log == ["held myapp.background"])

        core.answerBackground()
        await written.value

        #expect(time.log == ["held myapp.background", "released myapp.background"])
    }

    // Scenario: the core's write on the way out fails – the background time
    // is released all the same, and the failure shown.
    @Test func theBackgroundTimeIsReleasedWhenTheWriteFails() async {
        let core = FakeTransport()
        let time = FakeBackgroundTime()
        let client = core.client(backgroundTime: time)
        core.holdBackground(failing: .notMade(reason: "the store is gone"))

        let written = client.background()
        for _ in 0..<1_000 where !core.backgroundWaits { await Task.yield() }
        core.answerBackground()
        await written.value

        #expect(time.log == ["held myapp.background", "released myapp.background"])
        #expect(client.unhandled == "background: \(CoreError.notMade(reason: "the store is gone"))")
    }
}
