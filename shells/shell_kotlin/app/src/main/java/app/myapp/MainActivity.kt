package app.myapp

import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import app.myapp.core.CoreClient
import app.myapp.core.NotSetAsideShown
import app.myapp.core.StartFailure
import app.myapp.core.copied
import app.myapp.schema.Open
import app.myapp.schema.OpenAnswer
import app.myapp.schema.OpenOutcome_Failed
import app.myapp.schema.OpenOutcome_Opened
import app.myapp.schema.ShellFns
import app.myapp.schema.ShellOpen
import app.myapp.ui.MyAppTheme
import app.myapp.ui.RootScreen
import app.myapp.ui.StartFailedScreen
import app.myapp.ui.Texts
import app.myapp.ui.rootScreenViews
import app.myapp.ui.theme
import ch.smithery.amboss.AmbossJni
import ch.smithery.amboss.shell.AmbossShellRuntime
import ch.smithery.amboss.shell.NotSetAside
import ch.smithery.amboss.shell.ShellOpening
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The one activity. The core lives as long as the process ([Core]); the
 * activity is the window onto it, and its foreground tells the core when to
 * write everything at once and when it is back.
 */
class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        // The launch screen (Theme.App.Starting) hands over to the app's
        // theme; before super.onCreate, as the library asks.
        installSplashScreen()
        super.onCreate(savedInstanceState)
        Core.open(this)
        enableEdgeToEdge()
        setContent {
            MyAppTheme {
                Surface(Modifier.fillMaxSize()) {
                    val start by Core.start.collectAsState()
                    when (val core = start) {
                        CoreStart.Opening -> Unit
                        is CoreStart.Started -> Box(Modifier.fillMaxSize()) {
                            RootScreen(core.client)
                            if (BuildConfig.DEBUG) Unhandled(core.client, Modifier.align(Alignment.TopCenter))
                        }
                        is CoreStart.NotStarted -> {
                            val notSetAside by Core.notSetAside.collectAsState()
                            StartFailedScreen(core.failure, notSetAside, tryAgain = Core::tryAgain, startFresh = Core::startFresh)
                        }
                    }
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        Core.client()?.resume()
    }

    /**
     * The core writes everything pending on [Core.scope], which outlives the
     * activity. Android holds no background time to ask for: a process whose
     * activities stopped goes on running – the freezer of cached processes
     * waits seconds, the process is killed only under memory pressure –, so
     * a write of the state's few rows finishes. A longer write would need a
     * foreground service or WorkManager.
     */
    override fun onPause() {
        Core.client()?.let { client -> Core.scope.launch { client.background() } }
        super.onPause()
    }
}

/** A failure no domain code handled, shown over the screen in debug builds: a bug to fix with a failure path in the core. */
@Composable
private fun Unhandled(client: CoreClient, modifier: Modifier) {
    val message by client.unhandled.collectAsState()
    message?.let {
        Text(it, style = Texts.caption, color = client.theme.refusal, modifier = modifier.padding(client.theme.screen))
    }
}

/** Whether the core started: opening until its state is loaded. */
sealed interface CoreStart {
    data object Opening : CoreStart

    data class Started(val client: CoreClient) : CoreStart

    /** Why not, as the open's answer or the platform said it. */
    data class NotStarted(val failure: StartFailure) : CoreStart
}

/**
 * The core's opens and its state's set-asides, one at a time on [scope]: what
 * [Core] runs at the start and for the start-failed screen. A "Try again" or a
 * "Start fresh" while one runs does nothing.
 *
 * @property open how the core started, a failure logged and told as [CoreStart.NotStarted].
 * @property setAside why the state was not set aside; `null` once it lies aside or there was none.
 */
class CoreLaunch(
    private val scope: CoroutineScope,
    private val open: suspend () -> CoreStart,
    private val setAside: suspend () -> NotSetAsideShown?,
) {
    private val held = MutableStateFlow<CoreStart>(CoreStart.Opening)
    val start: StateFlow<CoreStart> = held.asStateFlow()
    private val heldNotSetAside = MutableStateFlow<NotSetAsideShown?>(null)

    /** Why "Start fresh" did not set the state aside; none before it was asked. */
    val notSetAside: StateFlow<NotSetAsideShown?> = heldNotSetAside.asStateFlow()

    /** Whether an open or a set aside is under way: a second tap waits for it, it does nothing. */
    private val busy = AtomicBoolean(false)

    /**
     * Opens: the first open, the start-failed screen's "Try again". Nothing
     * while an open or a set aside is under way.
     */
    fun tryAgain() {
        if (busy.compareAndSet(false, true)) openAgain()
    }

    /**
     * Sets the state aside and opens again on an empty one: the start-failed
     * screen's "Start fresh", once the user confirmed it. A refusal is shown on
     * the screen ([notSetAside]). Nothing while an open or a set aside is
     * under way.
     */
    fun startFresh() {
        if (!busy.compareAndSet(false, true)) return
        scope.launch {
            when (val refused = setAside()) {
                null -> openAgain()
                else -> {
                    heldNotSetAside.value = refused
                    busy.set(false)
                }
            }
        }
    }

    /** Opens on [scope], [busy] held until the start is known. */
    private fun openAgain() {
        held.value = CoreStart.Opening
        heldNotSetAside.value = null
        scope.launch {
            held.value = open()
            busy.set(false)
        }
    }
}

/**
 * The process's core: opened by the first activity, off the main thread –
 * again when the start-failed screen asks –, kept across rotations; why it
 * cannot open its database (logged). Never closed: closing does not write
 * what is pending – leaving the foreground does ([MainActivity.onPause]) –,
 * and the process ends without a close.
 */
object Core {
    /** The core's own: its views' pulls, its notices, the flush when the app leaves the foreground. */
    val scope = CoroutineScope(SupervisorJob())

    /** The app's database and whether the app's library loaded, once [open] ran. */
    @Volatile private var loaded: Result<String>? = null

    private val launch = CoreLaunch(
        scope,
        open = this::openLoaded,
        setAside = { loaded?.getOrNull()?.let { withContext(Dispatchers.IO) { setAside(it) } } },
    )
    val start: StateFlow<CoreStart> get() = launch.start

    /** Why "Start fresh" did not set the state aside; none before it was asked. */
    val notSetAside: StateFlow<NotSetAsideShown?> get() = launch.notSetAside
    private val opened = AtomicBoolean(false)

    /** The core's shell functions, once its library loaded; `null` before or when it did not. */
    private val fns: ShellFns? get() = loaded?.getOrNull()?.let { ShellFns(AmbossShellRuntime::call) }

    /** Opens the core, once for the process. */
    fun open(activity: ComponentActivity) {
        if (!opened.compareAndSet(false, true)) return
        val database = activity.applicationContext.filesDir.resolve("myapp.db").path
        loaded = runCatching {
            // Amboss keeps the JVM before the app's library does anything.
            AmbossJni.init(activity)
            System.loadLibrary("myapp_shell_bridge")
            AmbossJni.nativeInit()
            database
        }
        launch.tryAgain()
    }

    /**
     * Opens again: what the start-failed screen's "Try again" does, and what
     * follows a state set aside. Nothing while an open or a set aside is
     * under way ([CoreLaunch]).
     */
    fun tryAgain() = launch.tryAgain()

    /**
     * Sets the state aside – the database and the files beside it renamed,
     * nothing deleted, off the main thread – and opens again on an empty
     * one: the start-failed screen's "Start fresh", once the user confirmed
     * it. Where no state lies, the next open starts empty all the same; any
     * other refusal is shown on the screen, and after a refused rename
     * "Start fresh" is no longer offered: the files the text names may lie
     * under their new names. Nothing while an open or a set aside is under
     * way, nor where the app's library did not load.
     */
    fun startFresh() {
        if (loaded?.getOrNull() != null) launch.startFresh()
    }

    /** The state at [database] set aside; `null` once it lies aside or there was none, else why not (logged). */
    private fun setAside(database: String): NotSetAsideShown? =
        try {
            AmbossShellRuntime.setAside(database)
            null
        } catch (refused: NotSetAside) {
            if (refused.kind == NotSetAside.Kind.NoState) {
                null
            } else {
                Log.e("myapp", "The state was not set aside: ${refused.reason}")
                NotSetAsideShown(refused.reason, mayStartFresh = refused.kind != NotSetAside.Kind.NotRenamed)
            }
        }

    /** The core on the app's database, or why it could not start (logged); nothing opens before [open] ran. */
    private suspend fun openLoaded(): CoreStart {
        val loaded = loaded ?: return CoreStart.Opening
        return loaded.mapCatching { opened(it) }.getOrElse {
            Log.e("myapp", "The core could not start", it)
            CoreStart.NotStarted(StartFailure.notMade(it.message ?: it.toString(), fns))
        }
    }

    /**
     * The core on [database], opened naming the views of the first screen
     * ([rootScreenViews]), which start from the open's answer, and started;
     * or why it could not open (logged), with the answer's constants.
     */
    private suspend fun opened(database: String): CoreStart {
        val named = rootScreenViews
        val opening = AmbossShellRuntime.open(ShellOpen.message(Open(dbPath = database)), ShellOpen.views(named))
        val answer = OpenAnswer.fromBytes(opening.answer.copied())
        return when (val outcome = answer.outcome) {
            is OpenOutcome_Opened -> when (opening) {
                is ShellOpening.Opened -> CoreStart.Started(
                    CoreClient(opening.runtime, opening.runtime.listen(), scope, answer.constants, named.zip(outcome.views))
                        .also(CoreClient::start),
                )
                is ShellOpening.Failed -> notStarted(
                    StartFailure.of(
                        reason = null,
                        mayOpenAgain = false,
                        message = "a failed open answered as opened",
                        constants = answer.constants,
                        fns = fns,
                    ),
                )
            }
            is OpenOutcome_Failed ->
                notStarted(StartFailure.of(outcome.reason, outcome.mayOpenAgain, outcome.message, answer.constants, fns))
        }
    }

    private fun notStarted(failure: StartFailure): CoreStart {
        Log.e("myapp", "The core could not start: ${failure.message}")
        return CoreStart.NotStarted(failure)
    }

    /** The started core's client; `null` while it opens or when it could not. */
    fun client(): CoreClient? = (start.value as? CoreStart.Started)?.client
}
