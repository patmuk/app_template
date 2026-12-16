package app.myapp.ui

import android.util.Log
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.outlined.Circle
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextDecoration
import app.myapp.core.CoreClient
import app.myapp.core.CoreError
import app.myapp.schema.CorePhrase
import app.myapp.schema.CorePhrase_NoTodos
import app.myapp.schema.CorePhrase_OpenTodos
import app.myapp.schema.ShellFns
import app.myapp.schema.ShellPhrase_Add
import app.myapp.schema.ShellPhrase_AppTitle
import app.myapp.schema.ShellPhrase_Cancel
import app.myapp.schema.ShellPhrase_ClearDone
import app.myapp.schema.ShellPhrase_Delete
import app.myapp.schema.ShellPhrase_NewTodo
import app.myapp.schema.ShellPhrase_Rename
import app.myapp.schema.ShellPhrase_Save
import app.myapp.schema.TodoList
import app.myapp.schema.TodoModelEvent
import app.myapp.schema.TodoRow
import app.myapp.schema.TodoState
import app.myapp.schema.TodoTitle
import app.myapp.schema.ViewKind
import app.myapp.schema.text
import ch.smithery.amboss.shell.AmbossShellRuntime
import ch.smithery.amboss.shell.PulledView
import ch.smithery.amboss.shell.ShellFailure
import java.text.DateFormat
import java.util.Date
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/**
 * The sample's one screen: the todos, oldest first; a field to add one –
 * its button off while the core's title rule would refuse what is typed;
 * tap to mark done or open, the pencil to rename, the bin to delete; the
 * done ones cleared at once.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TodoListScreen(client: CoreClient) {
    val context = LocalContext.current
    val theme = client.theme
    val todos = remember(client) { TodoListState(client) }
    val list by todos.list.value.collectAsState()
    val refusal by todos.refusal.collectAsState()
    val scope = rememberCoroutineScope()
    var draft by rememberSaveable { mutableStateOf("") }
    var renaming by remember { mutableStateOf<TodoRow?>(null) }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(ShellPhrase_AppTitle.text(context), style = Texts.title) },
                actions = {
                    TextButton(
                        onClick = { scope.launch { todos.clearDone() } },
                        enabled = list.todos.any { it.state == TodoState.Done },
                    ) { Text(ShellPhrase_ClearDone.text(context)) }
                },
            )
        },
        bottomBar = {
            Surface(color = Colors.bar) {
                Column(
                    Modifier.fillMaxWidth().imePadding().padding(theme.screen),
                    verticalArrangement = Arrangement.spacedBy(Spacing.detail),
                ) {
                    Text(CorePhrase_OpenTodos(list.openCount.toLong()).text(context), style = Texts.caption)
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.related)) {
                        OutlinedTextField(
                            value = draft,
                            onValueChange = { draft = it },
                            placeholder = { Text(ShellPhrase_NewTodo.text(context)) },
                            singleLine = true,
                            modifier = Modifier.weight(1f),
                        )
                        Button(
                            onClick = { scope.launch { if (todos.add(draft)) draft = "" } },
                            enabled = !todos.refuses(draft),
                            modifier = Modifier.heightIn(min = Sizes.touch),
                        ) { Text(ShellPhrase_Add.text(context)) }
                    }
                    refusal?.let { Text(it.text(context), style = Texts.caption, color = theme.refusal) }
                }
            }
        },
    ) { padding ->
        Box(Modifier.fillMaxSize().padding(padding)) {
            if (list.todos.isEmpty()) {
                Text(CorePhrase_NoTodos.text(context), style = Texts.body, modifier = Modifier.align(Alignment.Center))
            }
            LazyColumn(Modifier.fillMaxSize()) {
                items(list.todos, key = { it.id.value.toLong() }) { row ->
                    TodoLine(
                        row = row,
                        theme = theme,
                        onToggle = { scope.launch { todos.toggle(row) } },
                        onRename = { renaming = row },
                        onDelete = { scope.launch { todos.delete(row) } },
                    )
                }
            }
        }
    }

    renaming?.let { row ->
        var title by remember(row.id) { mutableStateOf(row.title) }
        AlertDialog(
            onDismissRequest = { renaming = null },
            title = { Text(ShellPhrase_Rename.text(context)) },
            text = { OutlinedTextField(value = title, onValueChange = { title = it }, singleLine = true) },
            confirmButton = {
                TextButton(
                    onClick = {
                        renaming = null
                        scope.launch { todos.rename(row, title) }
                    },
                    enabled = !todos.refuses(title),
                ) { Text(ShellPhrase_Save.text(context)) }
            },
            dismissButton = { TextButton(onClick = { renaming = null }) { Text(ShellPhrase_Cancel.text(context)) } },
        )
    }
}

/** One todo: its state, its title, when it was added, and what can be done to it. */
@Composable
private fun TodoLine(row: TodoRow, theme: CoreTheme, onToggle: () -> Unit, onRename: () -> Unit, onDelete: () -> Unit) {
    val context = LocalContext.current
    val done = row.state == TodoState.Done
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = Sizes.touch)
            .clickable(onClick = onToggle)
            .padding(horizontal = theme.screen, vertical = Spacing.related),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Spacing.related),
    ) {
        Icon(
            if (done) Icons.Filled.CheckCircle else Icons.Outlined.Circle,
            contentDescription = null,
            modifier = Modifier.size(Sizes.icon),
        )
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Spacing.detail)) {
            Text(
                row.title,
                style = Texts.body,
                textDecoration = if (done) TextDecoration.LineThrough else null,
                color = if (done) Colors.secondary else Colors.primary,
            )
            Text(row.created(), style = Texts.caption, color = Colors.secondary)
        }
        IconButton(onClick = onRename) { Icon(Icons.Outlined.Edit, ShellPhrase_Rename.text(context)) }
        IconButton(onClick = onDelete) { Icon(Icons.Outlined.Delete, ShellPhrase_Delete.text(context)) }
    }
}

/** When it was added, in the user's locale and time zone. */
private fun TodoRow.created(): String =
    DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date(createdMs))

/**
 * The list as the screen shows it and the events it emits; a refusal's
 * phrase stays until the next event goes through. The title rule is the
 * core's, asked as the user types ([fns], on the calling thread).
 */
class TodoListState(
    private val client: CoreClient,
    private val fns: ShellFns = ShellFns(AmbossShellRuntime::call),
) {
    val list: PulledView<TodoList> =
        client.view(ViewKind.TodoList.value, TodoList(emptyList(), 0u)) { TodoList.fromBytes(it) }

    /**
     * Whether the core's title rule would refuse [title] if it were added or
     * a todo renamed to it now. A call that fails is a bug, logged: the
     * command is offered, and the core still refuses what it must.
     */
    fun refuses(title: String): Boolean =
        try {
            fns.titleRefusal(title) != null
        } catch (failure: ShellFailure) {
            Log.w("myapp", "the title rule: ${CoreError.of(failure).message}")
            false
        } catch (unreadable: RuntimeException) {
            Log.w("myapp", "the title rule's answer is unreadable", unreadable)
            false
        }

    private val refusalHeld = MutableStateFlow<CorePhrase?>(null)
    val refusal: StateFlow<CorePhrase?> = refusalHeld.asStateFlow()

    /** @return whether the todo was added. */
    suspend fun add(title: String): Boolean = emit(TodoModelEvent.add(TodoTitle(title)))

    suspend fun toggle(row: TodoRow) = emit(TodoModelEvent.toggleDone(row.id))

    suspend fun rename(row: TodoRow, title: String) =
        emit(TodoModelEvent.rename(row.id, TodoTitle(title)))

    suspend fun delete(row: TodoRow) = emit(TodoModelEvent.delete(row.id))

    suspend fun clearDone() = emit(TodoModelEvent.clearDone())

    /** Emits [event] (an `EventMessage`); whether it went through. */
    private suspend fun emit(event: ByteArray): Boolean =
        try {
            client.emit(event)
            refusalHeld.value = null
            true
        } catch (refused: CoreError.Refused) {
            refusalHeld.value = refused.phrase
            false
        } catch (failed: CoreError) {
            Log.w("myapp", "a todo event: ${failed.message}")
            false
        }
}
