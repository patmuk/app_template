package app.myapp.ui

import androidx.compose.runtime.Composable
import app.myapp.core.CoreClient
import app.myapp.schema.OpenView
import app.myapp.schema.ViewKind

/** The views the first screen shows first, named at the open: they come with its answer, so the screen shows without waiting for a pull. */
val rootScreenViews: List<OpenView> = listOf(OpenView(ViewKind.TodoList.value, ByteArray(0)))

/** The app's first screen: the sample's todo list, until your app's own. */
@Composable
fun RootScreen(client: CoreClient) {
    TodoListScreen(client)
}
