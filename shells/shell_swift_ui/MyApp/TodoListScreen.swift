import OSLog
import SwiftUI

/// The sample's one screen: the todos, oldest first; a field to add one –
/// its button off while the core's title rule would refuse what is typed;
/// tap to mark done or open, swipe to rename or delete; the done ones
/// cleared at once.
struct TodoListScreen: View {
    @State private var todos: TodoListState
    @State private var draft = ""
    @State private var renaming: TodoRow?
    @State private var newTitle = ""
    private let theme: Theme.Core

    init(client: CoreClient) {
        _todos = State(initialValue: TodoListState(client: client))
        theme = client.theme
    }

    var body: some View {
        let list = todos.list.value
        NavigationStack {
            List(list.todos, id: \.id) { row in
                Button {
                    Task { await todos.toggle(row) }
                } label: {
                    TodoLine(row: row)
                }
                .swipeActions {
                    Button(ShellPhrase.delete.text, role: .destructive) { Task { await todos.delete(row) } }
                    Button(ShellPhrase.rename.text) {
                        newTitle = row.title
                        renaming = row
                    }
                }
            }
            .overlay {
                if list.todos.isEmpty { ContentUnavailableView(CorePhrase.noTodos.text, systemImage: "checklist") }
            }
            .navigationTitle(ShellPhrase.appTitle.text)
            .toolbar {
                ToolbarItem(placement: .status) {
                    Text(CorePhrase.openTodos(count: Int64(list.openCount)).text).font(Theme.Text.caption)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(ShellPhrase.clearDone.text) { Task { await todos.clearDone() } }
                        .disabled(list.todos.allSatisfy { $0.state == .open })
                }
            }
            .safeAreaInset(edge: .bottom) { addField }
            .alert(ShellPhrase.rename.text, isPresented: renamingShown) {
                TextField(ShellPhrase.newTodo.text, text: $newTitle)
                Button(ShellPhrase.save.text) {
                    if let row = renaming { Task { await todos.rename(row, to: newTitle) } }
                }
                .disabled(todos.refuses(newTitle))
                Button(ShellPhrase.cancel.text, role: .cancel) {}
            }
        }
    }

    private var addField: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.detail) {
            HStack(spacing: Theme.Spacing.related) {
                TextField(ShellPhrase.newTodo.text, text: $draft)
                    .font(Theme.Text.body)
                    .padding(Theme.Spacing.related)
                    .background(Theme.Colors.field, in: .rect(cornerRadius: Theme.Radius.control))
                    .onSubmit(add)
                Button(ShellPhrase.add.text, action: add)
                    .frame(minHeight: Theme.Size.touch)
                    .disabled(todos.refuses(draft))
            }
            if let refusal = todos.refusal {
                Text(refusal.text).font(Theme.Text.caption).foregroundStyle(theme.refusal)
            }
        }
        .padding(theme.screen)
        .background(Theme.Colors.bar)
    }

    private var renamingShown: Binding<Bool> {
        Binding {
            renaming != nil
        } set: {
            if !$0 { renaming = nil }
        }
    }

    private func add() {
        Task { if await todos.add(title: draft) { draft = "" } }
    }
}

/// One todo: its state, its title, when it was added.
private struct TodoLine: View {
    let row: TodoRow

    var body: some View {
        HStack(spacing: Theme.Spacing.related) {
            Image(systemName: row.state == .done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: Theme.Size.icon))
            VStack(alignment: .leading, spacing: Theme.Spacing.detail) {
                Text(row.title).font(Theme.Text.body).strikethrough(row.state == .done)
                Text(row.created.formatted(date: .abbreviated, time: .shortened))
                    .font(Theme.Text.caption)
                    .foregroundStyle(Theme.Colors.secondary)
            }
        }
        .foregroundStyle(row.state == .done ? Theme.Colors.secondary : Theme.Colors.primary)
        .frame(minHeight: Theme.Size.touch)
    }
}

extension TodoRow {
    /// When it was added, in the user's time zone once formatted.
    var created: Date { Date(timeIntervalSince1970: TimeInterval(createdMs) / 1000) }
}

/// The list as the screen shows it and the events it emits; a refusal's
/// phrase stays until the next event goes through. The title rule is the
/// core's, asked as the user types (`ShellFns`, on the main thread).
@Observable
@MainActor
final class TodoListState {
    let list: PulledView<TodoList>
    private(set) var refusal: CorePhrase?
    @ObservationIgnored private let client: CoreClient
    @ObservationIgnored private let fns: ShellFns

    init(client: CoreClient, fns: ShellFns = ShellFns(call: AmbossShellRuntime.call)) {
        self.client = client
        self.fns = fns
        list = client.view(ViewKind.todoList.rawValue, TodoList(todos: [], openCount: 0)) {
            try TodoList([UInt8]($0))
        }
    }

    /// Whether the core's title rule would refuse `title` if it were added
    /// or a todo renamed to it now. A call that fails is a bug, logged: the
    /// command is offered, and the core still refuses what it must.
    func refuses(_ title: String) -> Bool {
        do {
            return try fns.titleRefusal(draft: title) != nil
        } catch {
            Logger(subsystem: "app.myapp", category: "todos").error("the title rule: \(String(describing: error))")
            return false
        }
    }

    /// - Returns: whether the todo was added.
    @discardableResult
    func add(title: String) async -> Bool {
        await emit(TodoModelEvent.add(title: TodoTitle(rawValue: title)))
    }
    func toggle(_ row: TodoRow) async { await emit(TodoModelEvent.toggleDone(id: row.id)) }
    func rename(_ row: TodoRow, to title: String) async {
        await emit(TodoModelEvent.rename(id: row.id, title: TodoTitle(rawValue: title)))
    }
    func delete(_ row: TodoRow) async { await emit(TodoModelEvent.delete(id: row.id)) }
    func clearDone() async { await emit(TodoModelEvent.clearDone()) }

    /// Emits `event` (an `EventMessage`); whether it went through.
    @discardableResult
    private func emit(_ event: [UInt8]) async -> Bool {
        do throws(CoreError) {
            try await client.emit(event)
            refusal = nil
            return true
        } catch .refused(let phrase) {
            refusal = phrase
            return false
        } catch {
            Logger(subsystem: "app.myapp", category: "todos").error("a todo event: \(String(describing: error))")
            return false
        }
    }
}
