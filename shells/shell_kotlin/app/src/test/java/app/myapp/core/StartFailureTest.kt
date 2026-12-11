package app.myapp.core

import app.myapp.schema.OpenFailure
import app.myapp.schema.ShellFnArgs_StartHelp
import app.myapp.schema.ShellFns
import app.myapp.schema.StartAction
import app.myapp.schema.StartHelp
import app.myapp.schema.StartInstruction
import app.myapp.schema.TextPhrase_StartFailed
import app.myapp.schema.TextPhrase_StartFailedUnreadable
import ch.smithery.amboss.shell.ShellFailure
import com.google.flatbuffers.FlatBufferBuilder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * The start-failed screen's failure: its help asked of the core's rule –
 * through a stand-in of the core's call with the answer the core gives, a JVM
 * test loads no native library –, and the fallback where it cannot be asked.
 */
class StartFailureTest {
    // Scenario: the open fails as unreadable, opening again not working:
    // the failure asks the core's rule with the reason and whether opening
    // again may work, and holds its answer – "the data does not load",
    // "Start fresh" –; the core's text is the line under it.
    @Test
    fun theFailureHoldsWhatTheCoresRuleAnswers() {
        val asked = mutableListOf<ShellFnArgs_StartHelp>()
        val fns = ShellFns { _, args ->
            asked += ShellFnArgs_StartHelp.fromBytes(args)
            startHelpBytes(StartInstruction.Unreadable, listOf(StartAction.StartFresh))
        }

        val failure = StartFailure.of(OpenFailure.Unreadable, mayOpenAgain = false, message = "the core's text", constants = null, fns = fns)

        assertEquals(listOf(ShellFnArgs_StartHelp(OpenFailure.Unreadable, false)), asked)
        assertEquals(StartHelp(StartInstruction.Unreadable, listOf(StartAction.StartFresh)), failure.help)
        assertEquals(TextPhrase_StartFailedUnreadable, failure.help?.instruction?.phrase)
        assertEquals(TextPhrase_StartFailed("the core's text"), failure.errorLine)
    }

    // Scenario: the rule cannot be asked – the app's library did not load,
    // the call fails, its answer is unreadable –: the failure holds no
    // help, the screen tells the error's line alone.
    @Test
    fun aRuleNotAskedLeavesTheErrorLineAlone() {
        val failing = ShellFns { _, _ -> throw ShellFailure.NotMade("no library") }
        val unreadable = ShellFns { _, _ -> byteArrayOf(1, 2, 3) }

        assertNull(StartFailure.notMade("no library", fns = null).help)
        assertNull(StartFailure.of(OpenFailure.Unreadable, false, "the core's text", null, failing).help)
        assertNull(StartFailure.of(OpenFailure.Unreadable, false, "the core's text", null, unreadable).help)
    }

    // Scenario: every instruction has a phrase of its own.
    @Test
    fun eachInstructionHasAPhraseOfItsOwn() {
        val phrases = StartInstruction.entries.map { it.phrase }
        assertEquals(StartInstruction.entries.size, phrases.toSet().size)
    }
}

/**
 * The result of the shell function `start_help` as the core writes it: a
 * `ShellFnResult_StartHelp` holding the `StartHelp` – instruction, actions.
 */
private fun startHelpBytes(instruction: StartInstruction, actions: List<StartAction>): ByteArray {
    val b = FlatBufferBuilder(64).forceDefaults(true)
    b.startVector(1, actions.size, 1)
    actions.reversed().forEach { b.addByte(it.value.toByte()) }
    val vector = b.endVector()
    b.startTable(2)
    b.addByte(0, instruction.value.toByte(), 0)
    b.addOffset(1, vector, 0)
    val help = b.endTable()
    b.startTable(1)
    b.addOffset(0, help, 0)
    b.finish(b.endTable())
    return b.sizedByteArray()
}
