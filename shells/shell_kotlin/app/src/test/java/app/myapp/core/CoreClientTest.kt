package app.myapp.core

import app.myapp.schema.AppConstants
import app.myapp.schema.OpenView
import app.myapp.schema.OpenedView
import app.myapp.schema.Palette
import app.myapp.schema.Swatch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertSame
import org.junit.Test

/**
 * The client against a stand-in of the core's transport, its views read as
 * one byte: pulled at once and on their kind's notice, one per kind and
 * arguments; the lifecycle and the failures no domain code handled.
 */
class CoreClientTest {
    // Scenario: a view the screen asks for is pulled at once; a stale notice
    // of its kind pulls it again, one of another kind does not.
    @Test
    fun aViewIsPulledAtOnceAndAgainOnItsStaleNotice() = runTest {
        val core = FakeTransport()
        val view = client(core).view(COUNTER, 0) { it.first().toInt() }

        assertEquals(1, view.current())
        core.tellStale(OTHER)
        testScheduler.runCurrent()
        assertEquals(1, core.pulls(COUNTER))
        core.tellStale(COUNTER)

        assertEquals(2, view.first { it == 2 })
    }

    // Scenario: a view named at the open starts from the bytes its answer
    // holds, without a pull; its kind's stale notice pulls it.
    @Test
    fun aViewNamedAtTheOpenStartsFromItsAnswer() = runTest {
        val core = FakeTransport()
        val client = client(core, opened = listOf(OpenView(COUNTER, ByteArray(0)) to answered(COUNTER, 9)))

        val view = client.view(COUNTER, 0) { it.first().toInt() }
        testScheduler.runCurrent()

        assertEquals(9, view.value.value)
        assertEquals(0, core.pulls(COUNTER))
        core.tellStale(COUNTER)
        assertEquals(1, view.first { it == 1 })
    }

    // Scenario: a view whose value may be none is named at the open, and
    // its answer reads as none: the view starts at none – not at its
    // initial value – without a pull.
    @Test
    fun aViewAnsweredNoneStartsAtNone() = runTest {
        val core = FakeTransport()
        val client = client(core, opened = listOf(OpenView(COUNTER, ByteArray(0)) to answered(COUNTER, 0)))

        val view = client.view<Int?>(COUNTER, 5) { bytes -> bytes.first().toInt().takeIf { it != 0 } }
        testScheduler.runCurrent()

        assertEquals(null, view.value.value)
        assertEquals(0, core.pulls(COUNTER))
    }

    // Scenario: a stale notice of a view's kind comes before a screen asks
    // for the view named at the open: its answer is stale, so the view is
    // pulled at once.
    @Test
    fun aStaleNoticeBeforeTheViewIsAskedDropsItsAnswer() = runTest {
        val core = FakeTransport()
        val client = client(core, opened = listOf(OpenView(COUNTER, ByteArray(0)) to answered(COUNTER, 9)))
        core.tellStale(COUNTER)
        testScheduler.runCurrent()

        val view = client.view(COUNTER, 0) { it.first().toInt() }

        assertEquals(1, view.current())
        assertEquals(1, core.pulls(COUNTER))
    }

    // Scenario: the same view asked twice is the same view; its arguments
    // tell two views of one kind apart.
    @Test
    fun aViewIsOnePerKindAndArguments() = runTest {
        val client = client(FakeTransport())

        val view = client.view(COUNTER, 0) { it.first().toInt() }

        assertSame(view, client.view(COUNTER, 0) { it.first().toInt() })
        assertNotSame(view, client.view(COUNTER, 0, byteArrayOf(5)) { it.first().toInt() })
    }

    // Scenario: a failure no domain code handled reaches the client, which
    // the activity shows in debug builds.
    @Test
    fun anUnhandledFailureIsShown() = runTest {
        val core = FakeTransport()
        val client = client(core)

        core.tellUnhandled("a bug")
        testScheduler.runCurrent()

        assertEquals("a bug", client.unhandled.value)
    }

    // Scenario: the lifecycle the app reports reaches the core in order.
    @Test
    fun theLifecycleReachesTheCore() = runTest {
        val core = FakeTransport()
        val client = client(core)

        client.start()
        client.resume()
        client.background()

        assertEquals(listOf("start", "resume", "background"), core.calls)
    }

    private companion object {
        /** Two kinds of view the stand-in has. */
        const val COUNTER: UShort = 7u
        const val OTHER: UShort = 8u
    }
}

/** A client over [core] on the test's scheduler, as the app makes one: the test's constants, the views [opened] as an open's answer holds them. */
fun TestScope.client(core: FakeTransport, opened: List<Pair<OpenView, OpenedView>> = emptyList()) =
    CoreClient(core, core.notices, backgroundScope, testConstants, opened, StandardTestDispatcher(testScheduler))

/** The app's constants as the tests stand them in: the core's own come with an open's answer. */
val testConstants = AppConstants("Test", Palette(Swatch(1u, 2u, 3u), Swatch(4u, 5u, 6u)), 16u)

/** The open's answer for the view of [kind]: one byte, [value], at a digest of its own. */
private fun answered(kind: UShort, value: Int) =
    OpenedView(kind = kind, bytes = byteArrayOf(value.toByte()), digest = ByteArray(16) { 7 })
