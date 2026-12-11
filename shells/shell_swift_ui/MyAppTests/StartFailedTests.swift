import Foundation
import Testing

@testable import MyApp

/// The start-failed screen's rule asked of the real core per reason, its
/// fallback where it cannot be asked, the real core's shell-function call,
/// the real core's failed open, set aside and opened again, and the opens
/// and set-asides one at a time.
@MainActor
struct StartFailedTests {
    private func failed(_ reason: OpenFailure?, mayOpenAgain: Bool) -> StartFailure {
        StartFailure(reason: reason, mayOpenAgain: mayOpenAgain, message: "the core's text", constants: nil)
    }

    // Scenario: the open fails for a reason, with whether opening again may
    // work as the answer says it: the screen tells what the core's rule
    // says – its instruction worded, its actions – and the core's text as
    // the line under it; an open not made is a bug to report.
    @Test func theScreenTellsWhatTheCoresRuleSays() {
        let cases: [(StartFailure, TextPhrase, [StartAction])] = [
            (failed(.storageFull, mayOpenAgain: true), .startFailedStorageFull, [.tryAgain]),
            (failed(.unreadable, mayOpenAgain: false), .startFailedUnreadable, [.startFresh]),
            (failed(.newerVersion, mayOpenAgain: false), .startFailedNewerVersion, []),
            (.notMade("no library"), .startFailedBug, []),
        ]
        for (failure, instruction, actions) in cases {
            #expect(failure.help?.instruction.phrase == instruction)
            #expect(failure.help?.actions == actions)
            #expect(failure.errorLine == .startFailed(reason: failure.message))
        }
    }

    // Scenario: the rule cannot be asked – the core's library refuses the
    // call –: the screen tells the error's line alone, offers nothing to
    // try, only copying the text.
    @Test func aRuleNotAskedLeavesTheErrorLineAlone() {
        let refusing = ShellFns { _, _ in throw ShellFailure.notMade(reason: "no library") }

        let failure = StartFailure(
            reason: .unreadable, mayOpenAgain: true, message: "the core's text", constants: nil, fns: refusing)

        #expect(failure.help == nil)
        #expect(failure.errorLine == .startFailed(reason: "the core's text"))
    }

    // Scenario: every instruction has a phrase of its own.
    @Test func eachInstructionHasAPhraseOfItsOwn() {
        let all: [StartInstruction] = [.storageFull, .noAccess, .unreadable, .newerVersion, .bug, .other]
        #expect(Set(all.map(\.phrase)).count == all.count)
    }

    // Scenario: the real core is called with a kind no shell function has,
    // as every app's dispatcher answers it: refused with the error, which
    // names the kind.
    @Test func aCallOfNoShellFunctionIsRefusedWithItsError() {
        let noFunction: UInt16 = .max

        #expect {
            _ = try AmbossShellRuntime.call(noFunction, [])
        } throws: { error in
            guard case ShellFailure.failed(let bytes) = error else { return false }
            return String(decoding: bytes, as: UTF8.self).contains("no shell function is of the kind \(noFunction)")
        }
    }

    // Scenario: the app's database holds other bytes – damaged –: the real
    // core's open fails as unreadable, the screen offers to start fresh and
    // not to try again. Set aside, the damaged file lies whole under its
    // new name, and the next open at the path starts empty and opens.
    @Test func theRealCoresDamagedStateIsSetAsideAndTheNextOpenStarts() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let database = folder.appending(path: "myapp.db", directoryHint: .notDirectory)
        let damaged = Data(repeating: 0xab, count: 4096)
        try damaged.write(to: database)
        let path = database.path(percentEncoded: false)

        guard case .notStarted(let failure) = await CoreLaunch.open(database: path) else {
            Issue.record("a damaged state opened")
            return
        }
        #expect(failure.reason == .unreadable)
        #expect(failure.help?.actions == [.startFresh])
        #expect(failure.constants != nil)

        let setAside = try AmbossShellRuntime.setAside(dbPath: path)
        #expect(try Data(contentsOf: URL(filePath: setAside)) == damaged)
        guard case .started = await CoreLaunch.open(database: path) else {
            Issue.record("the empty state did not open")
            return
        }
    }

    // Scenario: the first open is under way, then – it failed as
    // unreadable, "Start fresh" confirmed – the state is being set aside:
    // taps on "Try again" and "Start fresh" meanwhile do nothing. Once the
    // state lies aside, the app opens once.
    @Test func aTapWhileAnOpenOrASetAsideRunsDoesNothing() async {
        let opens = HeldCalls<CoreStart>()
        let setAsides = HeldCalls<NotSetAsideShown?>()
        let launch = CoreLaunch(open: { await opens.call() }, setAside: { await setAsides.call() })

        await settled()
        launch.tryAgain()
        launch.startFresh()
        await settled()
        #expect((opens.count, setAsides.count) == (1, 0))

        opens.answer(.notStarted(failed(.unreadable, mayOpenAgain: true)))
        await settled()
        guard case .notStarted = launch.start else {
            Issue.record("the failed open is not told")
            return
        }
        launch.startFresh()
        await settled()
        launch.tryAgain()
        launch.startFresh()
        await settled()
        #expect((opens.count, setAsides.count) == (1, 1))

        setAsides.answer(nil)
        await settled()
        #expect((opens.count, setAsides.count) == (2, 1))
    }

    /// The main actor's other work run: the launch's tasks get as far as
    /// they can.
    private func settled() async {
        for _ in 0..<20 { await Task.yield() }
    }
}

/// Calls the test ends when it wants – each waits until `answer` –,
/// counted.
@MainActor
private final class HeldCalls<Answer: Sendable> {
    private(set) var count = 0
    private var waiting: [CheckedContinuation<Answer, Never>] = []

    func call() async -> Answer {
        count += 1
        return await withCheckedContinuation { waiting.append($0) }
    }

    /// Ends every waiting call with `answer`.
    func answer(_ answer: Answer) {
        let ended = waiting
        waiting = []
        for call in ended { call.resume(returning: answer) }
    }
}
