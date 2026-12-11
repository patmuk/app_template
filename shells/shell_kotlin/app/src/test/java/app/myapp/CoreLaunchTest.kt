package app.myapp

import app.myapp.core.NotSetAsideShown
import app.myapp.core.StartFailure
import app.myapp.schema.OpenFailure
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * The core's opens and set-asides, one at a time, over stand-ins of the open
 * and the set-aside that end when the test says – a JVM test loads no native
 * library.
 */
class CoreLaunchTest {
    // Scenario: the first open is under way, then – it failed as unreadable,
    // "Start fresh" confirmed – the state is being set aside: taps on "Try
    // again" and "Start fresh" meanwhile do nothing. Once the state lies
    // aside, the app opens once.
    @Test
    fun aTapWhileAnOpenOrASetAsideRunsDoesNothing() = runTest {
        var opens = 0
        var setAsides = 0
        val opening = CompletableDeferred<CoreStart>()
        val settingAside = CompletableDeferred<NotSetAsideShown?>()
        val launch = CoreLaunch(
            backgroundScope,
            open = {
                opens += 1
                if (opens == 1) opening.await() else unreadable()
            },
            setAside = {
                setAsides += 1
                settingAside.await()
            },
        )

        launch.tryAgain()
        testScheduler.runCurrent()
        launch.tryAgain()
        launch.startFresh()
        testScheduler.runCurrent()
        assertEquals(1 to 0, opens to setAsides)

        opening.complete(unreadable())
        testScheduler.runCurrent()
        assertEquals(unreadable(), launch.start.value)
        launch.startFresh()
        testScheduler.runCurrent()
        launch.tryAgain()
        launch.startFresh()
        testScheduler.runCurrent()
        assertEquals(1 to 1, opens to setAsides)

        settingAside.complete(null)
        testScheduler.runCurrent()
        assertEquals(2 to 1, opens to setAsides)
    }

    /** A start that failed as unreadable, opening again possibly working. */
    private fun unreadable(): CoreStart = CoreStart.NotStarted(
        StartFailure(OpenFailure.Unreadable, mayOpenAgain = true, message = "the core's text", constants = null, help = null),
    )
}
