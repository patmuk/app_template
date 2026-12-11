import SwiftUI

/// The app's first screen: the sample's todo list, until your app's own.
struct RootScreen: View {
    /// The views this screen shows first, named at the open: they come with
    /// its answer, so the screen shows without waiting for a pull.
    static let views = [OpenView(kind: ViewKind.todoList.rawValue, args: [])]

    @Environment(CoreClient.self) private var client

    var body: some View {
        TodoListScreen(client: client)
    }
}
