package app.myapp.ui

import app.myapp.core.FakeTransport
import app.myapp.core.client
import app.myapp.schema.PhraseMessage
import app.myapp.schema.ShellFnArgs_TitleRefusal
import app.myapp.schema.ShellFns
import app.myapp.schema.TextPhrase
import app.myapp.schema.TextPhrase_TitleEmpty
import app.myapp.schema.TodoId
import app.myapp.schema.TodoModelEvent
import app.myapp.schema.TodoRow
import app.myapp.schema.TodoState
import app.myapp.schema.TodoTitle
import app.myapp.schema.ViewKind
import com.google.flatbuffers.FlatBufferBuilder
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The screen's state against a stand-in of the core's transport: what the screen sees after a stale notice and a refused event. */
class TodoListClientTest {
    // Scenario: the core tells the list stale; the client pulls it and the
    // screen's list holds the new todo.
    @Test
    fun aStaleNoticePullsTheList() = runTest {
        val core = FakeTransport().apply { setView(LIST, todoListBytes(emptyList())) }
        val todos = TodoListState(client(core))
        testScheduler.runCurrent()
        assertEquals(emptyList<TodoRow>(), todos.list.value.value.todos)

        core.setView(LIST, todoListBytes(listOf(TodoRow(TodoId(1u), "Milk", TodoState.Open, 0))))
        core.tellStale(LIST)

        val list = todos.list.first { it.todos.isNotEmpty() }
        assertEquals(listOf("Milk"), list.todos.map { it.title })
        assertEquals(1u, list.openCount)
    }

    // Scenario: a blank title is refused; the screen shows the refusal's
    // phrase and the core got the event.
    @Test
    fun aRefusedAddShowsItsPhrase() = runTest {
        val core = FakeTransport().apply {
            setView(LIST, todoListBytes(emptyList()))
            refusal = phraseBytes(TextPhrase_TitleEmpty)
        }
        val todos = TodoListState(client(core))

        val added = todos.add(" ")

        assertEquals(false, added)
        assertEquals(TextPhrase_TitleEmpty, todos.refusal.value)
        assertEquals(
            listOf(TodoModelEvent.add(TodoTitle(" ")).toList()),
            core.emitted.map { it.toList() },
        )
    }

    // Scenario: a view's bytes come as the runtime hands them – a read-only
    // buffer over its direct memory, which a slice of the buffer does not
    // keep reachable on Android. The client reads the view fully into the
    // typed layer's values: once the pull landed, the runtime's memory is
    // overwritten (as if given back and reused), and the list read before
    // still holds its todos.
    @Test
    fun aViewIsReadFullyOutOfTheHandedBuffer() = runTest {
        val rows = listOf(TodoRow(TodoId(1u), "Milk", TodoState.Open, 0), TodoRow(TodoId(2u), "Eggs", TodoState.Done, 5))
        val core = FakeTransport().apply { setView(LIST, todoListBytes(rows)) }
        val todos = TodoListState(client(core))

        val read = todos.list.current()
        val memory = checkNotNull(core.handedMemory)
        for (at in 0 until memory.capacity()) memory.put(at, 0)

        assertEquals(rows, read.todos)
        assertEquals(rows, todos.list.value.value.todos)
        assertEquals(1u, todos.list.value.value.openCount)
    }

    // Scenario: the screen asks the title rule as the user types, through
    // the typed layer's ShellFns over the transport's call (a stand-in of
    // the core's here, with the answers the core gives: a JVM test loads no
    // native library): a draft the core refuses is refused, one it takes is
    // not; each draft reached the call.
    @Test
    fun theTitleRuleIsAskedThroughTheShellFunctions() = runTest {
        val answers = mapOf(" " to titleRefusalBytes(empty = true), "Milk" to titleRefusalBytes(empty = false))
        val drafts = mutableListOf<String>()
        val fns = ShellFns { _, args ->
            val draft = ShellFnArgs_TitleRefusal.fromBytes(args).draft
            drafts += draft
            answers.getValue(draft)
        }
        val todos = TodoListState(client(FakeTransport()), fns)

        assertTrue(todos.refuses(" "))
        assertFalse(todos.refuses("Milk"))
        assertEquals(listOf(" ", "Milk"), drafts)
    }

    // Scenario: the title rule's answer cannot be read – bytes of no
    // result –: logged, the command stays offered.
    @Test
    fun anUnreadableTitleRuleAnswerRefusesNothing() = runTest {
        val todos = TodoListState(client(FakeTransport()), ShellFns { _, _ -> byteArrayOf(1, 2, 3) })

        assertFalse(todos.refuses(" "))
    }

    private companion object {
        val LIST: UShort = ViewKind.TodoList.value
    }
}

/**
 * The result of the shell function `title_refusal` as the core writes it: a
 * `ShellFnResult_TitleRefusal` holding the union `TitleRefusal` – `Empty`
 * (tag 1, an empty table) when [empty], else none.
 */
private fun titleRefusalBytes(empty: Boolean): ByteArray {
    val b = FlatBufferBuilder(64).forceDefaults(true)
    val member = if (empty) {
        b.startTable(0)
        b.endTable()
    } else {
        0
    }
    b.startTable(2)
    if (empty) {
        b.addByte(0, 1, 0)
        b.addOffset(1, member, 0)
    }
    b.finish(b.endTable())
    return b.sizedByteArray()
}

/**
 * A `TodoList` view's bytes as the core writes them: the tables at the
 * schema's slots – `TodoRow`: id, title, state, created_ms; `TodoList`:
 * todos, open_count.
 */
private fun todoListBytes(rows: List<TodoRow>): ByteArray {
    val b = FlatBufferBuilder(256).forceDefaults(true)
    val tables = rows.map { row ->
        val title = b.createString(row.title)
        b.startTable(4)
        b.addLong(0, row.id.value.toLong(), 0)
        b.addOffset(1, title, 0)
        b.addByte(2, row.state.value.toByte(), 0)
        b.addLong(3, row.createdMs, 0)
        b.endTable()
    }
    val todos = b.createVectorOfTables(tables.toIntArray())
    b.startTable(2)
    b.addOffset(0, todos, 0)
    b.addInt(1, rows.count { it.state == TodoState.Open }, 0)
    b.finish(b.endTable())
    return b.sizedByteArray()
}

/**
 * The `PhraseMessage` of [phrase], a phrase without values: the union's
 * member whose tag reads as it, an empty table.
 */
private fun phraseBytes(phrase: TextPhrase): ByteArray =
    (1..255).asSequence().map { tag ->
        val b = FlatBufferBuilder(64).forceDefaults(true)
        b.startTable(0)
        val member = b.endTable()
        b.startTable(2)
        b.addByte(0, tag.toByte(), 0)
        b.addOffset(1, member, 0)
        b.finish(b.endTable())
        b.sizedByteArray()
    }.first { runCatching { PhraseMessage.fromBytes(it).phrase }.getOrNull() == phrase }
