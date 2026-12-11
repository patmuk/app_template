import FlatBuffers
import Foundation
import Testing

@testable import MyApp

/// The screen's state against a stand-in of the core's transport – what
/// the screen sees after a stale notice and after a refused event – and
/// against the real core, the bridge's static library linked into the app
/// the tests run in.
@MainActor
struct TodoListClientTests {
    private let list = ViewKind.todoList.rawValue

    // Scenario: the core tells the list stale; the client pulls it and
    // the screen's list holds the new todo.
    @Test func aStaleNoticePullsTheList() async throws {
        let core = FakeTransport()
        core.setView(list, todoListBytes([]))
        let todos = TodoListState(client: core.client())
        await todos.list.current()
        #expect(todos.list.value.todos.isEmpty)

        core.setView(list, todoListBytes([TodoRow(id: TodoId(rawValue: 1), title: "Milk", state: .open, createdMs: 0)]))
        core.tellStale(list)

        let pulled = await todos.list.first { !$0.todos.isEmpty }
        #expect(pulled.todos.map(\.title) == ["Milk"])
        #expect(pulled.openCount == 1)
    }

    // Scenario: a blank title is refused; the screen shows the refusal's
    // phrase and the core got the event.
    @Test func aRefusedAddShowsItsPhrase() async throws {
        let core = FakeTransport()
        core.setView(list, todoListBytes([]))
        core.refuse(with: phraseBytes(.titleEmpty))
        let todos = TodoListState(client: core.client())

        let added = await todos.add(title: " ")

        #expect(!added)
        #expect(todos.refusal == .titleEmpty)
        #expect(core.emitted == [Data(TodoModelEvent.add(title: TodoTitle(rawValue: " ")))])
    }

    // Scenario: on a fresh database of the real core, "Milk" is added and
    // the list shows it; a blank title is refused with the phrase the
    // screen shows.
    @Test func theRealCoreAddsATodoAndRefusesABlankOne() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let client = try await openedClient(in: folder)
        client.start()
        let todos = TodoListState(client: client)

        #expect(await todos.add(title: "Milk"))
        let pulled = await todos.list.first { !$0.todos.isEmpty }
        #expect(pulled.todos.map(\.title) == ["Milk"])

        #expect(await todos.add(title: " ") == false)
        #expect(todos.refusal == .titleEmpty)
        // The runtime's free does not write: the app leaves the foreground
        // before it lets the core go.
        await client.background().value
    }

    // Scenario: the real core reads a 201-character title as the add's
    // `TodoTitle` and refuses it there, by the title rule: the screen shows
    // the rule's phrase with its maximum, and the list stays empty.
    @Test func theRealCoreRefusesATooLongTitleWithItsMaximum() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let client = try await openedClient(in: folder)
        client.start()
        let todos = TodoListState(client: client)

        #expect(await todos.add(title: String(repeating: "x", count: 201)) == false)
        #expect(todos.refusal == .titleTooLong(max: 200))
        #expect(todos.list.value.todos.isEmpty)
        await client.background().value
    }

    // Scenario: the real core opens naming the first screen's views: the
    // answer holds the app's constants and the list, which the screen's
    // list starts from.
    @Test func theRealCoreAnswersTheOpenWithTheConstantsAndTheList() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        let client = try await openedClient(in: folder)
        let todos = TodoListState(client: client)

        #expect(client.constants.appName == "MyApp")
        #expect(client.constants.screenSpacing > 0)
        #expect(todos.list.value.todos.isEmpty)
        await client.background().value
    }

    // Scenario: the screen asks the core's title rule as the user types –
    // the transport's synchronous call into the real core, on the main
    // thread, no runtime needed: a blank or too long draft is refused, a
    // title is not.
    @Test func theTitleRuleIsTheCoresAskedSynchronously() throws {
        let fns = ShellFns(call: AmbossShellRuntime.call)

        #expect(try fns.titleRefusal(draft: " ") == .empty)
        #expect(try fns.titleRefusal(draft: String(repeating: "x", count: 201)) == .tooLong(max: 200))
        #expect(try fns.titleRefusal(draft: " Milk ") == nil)
        let todos = TodoListState(client: FakeTransport().client(), fns: fns)
        #expect(todos.refuses(" "))
        #expect(!todos.refuses("Milk"))
    }
}

/// A folder of the test's own for a database.
private func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

/// The real core on a fresh database in `folder`, opened as the app opens
/// it: naming the first screen's views, the client started from the answer.
@MainActor
private func openedClient(in folder: URL) async throws -> CoreClient {
    let database = folder.appending(path: "myapp.db", directoryHint: .notDirectory)
    let open = Open(dbPath: database.path(percentEncoded: false))
    let named = RootScreen.views
    let opening = try await AmbossShellRuntime.open(
        message: Data(ShellOpen.message(open: open)), views: Data(ShellOpen.views(views: named)))
    let answer = try OpenAnswer([UInt8](opening.answer))
    guard case .opened(let runtime, _) = opening, case .opened(let views) = answer.outcome else {
        throw CoreError.notMade(reason: "the open failed: \(answer.outcome)")
    }
    return try CoreClient(runtime: runtime, constants: answer.constants, opened: Array(zip(named, views)))
}

/// A `TodoList` view's bytes as the core writes them: the tables at the
/// schema's slots – `TodoRow`: id, title, state, created_ms; `TodoList`:
/// todos, open_count.
private func todoListBytes(_ rows: [TodoRow]) -> Data {
    var b = FlatBufferBuilder(initialSize: 256)
    var tables: [Offset] = []
    for row in rows {
        let title = b.create(string: row.title)
        let start = b.startTable(with: 4)
        b.add(element: row.id.rawValue, at: 4)
        b.add(offset: title, at: 6)
        b.add(element: row.state.rawValue, at: 8)
        b.add(element: row.createdMs, at: 10)
        tables.append(Offset(offset: b.endTable(at: start)))
    }
    let todos = b.createVector(ofOffsets: tables)
    let start = b.startTable(with: 2)
    b.add(offset: todos, at: 4)
    b.add(element: UInt32(rows.count { $0.state == .open }), at: 6)
    b.finish(offset: Offset(offset: b.endTable(at: start)))
    return Data(b.sizedByteArray)
}

/// The `PhraseMessage` of `phrase`, a phrase without values: the union's
/// member whose tag reads as it, an empty table.
private func phraseBytes(_ phrase: TextPhrase) -> Data {
    for tag in UInt8(1)...UInt8.max {
        var b = FlatBufferBuilder(initialSize: 64)
        let empty = b.startTable(with: 0)
        let member = Offset(offset: b.endTable(at: empty))
        let start = b.startTable(with: 2)
        b.add(element: tag, at: 4)
        b.add(offset: member, at: 6)
        b.finish(offset: Offset(offset: b.endTable(at: start)))
        let bytes = b.sizedByteArray
        if (try? PhraseMessage(bytes))?.phrase == phrase { return Data(bytes) }
    }
    preconditionFailure("no tag of the schema's TextPhrase reads as \(phrase)")
}
