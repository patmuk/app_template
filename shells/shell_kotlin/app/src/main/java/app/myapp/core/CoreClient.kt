package app.myapp.core

import android.util.Log
import app.myapp.schema.AppConstants
import app.myapp.schema.ErrorMessage
import app.myapp.schema.OpenView
import app.myapp.schema.OpenedView
import app.myapp.schema.PhraseMessage
import app.myapp.schema.ProcessingError
import app.myapp.schema.TextPhrase
import ch.smithery.amboss.shell.PulledView
import ch.smithery.amboss.shell.ShellFailure
import ch.smithery.amboss.shell.ShellNotices
import ch.smithery.amboss.shell.ShellTransport
import ch.smithery.amboss.shell.ViewDigest
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/**
 * The screens' hold on the Rust core: the app's [constants] and the first
 * views the open was answered with, events out ([emit]), the views pulled
 * back when the core tells them stale ([view]). No rule lives here: what an
 * event means is the core's, its bytes the typed layer's.
 *
 * @param opened the views named at the open, each with its answer: where
 *   each starts.
 */
class CoreClient(
    private val transport: ShellTransport,
    notices: ShellNotices,
    private val scope: CoroutineScope,
    /** The app's constants, as the open's answer handed them. */
    val constants: AppConstants,
    opened: List<Pair<OpenView, OpenedView>> = emptyList(),
    private val background: CoroutineDispatcher = Dispatchers.IO,
) {
    /** Every view pulled so far, by its kind and its arguments: the same one asked again is the same view. */
    private val views = ConcurrentHashMap<ViewKey, PulledView<*>>()

    /**
     * The views the open's answer holds and no screen asked for yet. A stale
     * notice of its kind drops one – its view then pulls at once. Taken and
     * dropped under the lock of [views], so no notice falls between.
     */
    private val opened = HashMap<ViewKey, OpenedView>().apply {
        opened.forEach { (named, answered) -> putIfAbsent(ViewKey(named.kind, named.args.toList()), answered) }
    }

    private val unhandledHeld = MutableStateFlow<String?>(null)

    /** A failure no domain code handled, logged; the activity shows it in debug builds: a bug to fix with a failure path in the core. */
    val unhandled: StateFlow<String?> = unhandledHeld.asStateFlow()

    init {
        scope.launch { notices.stale.collect { markStale(it) } }
        scope.launch { notices.unhandled.collect { show(it) } }
    }

    /**
     * The view of [kind] (`ViewKind`'s value) with the bytes of its
     * arguments [args], read by [read] from its bytes: started from the
     * open's answer where it holds the view, else pulled now; again on each
     * stale notice of its kind; [initial] until the first pull lands.
     */
    // A key's view was made with that key's reader, so it holds the reader's type.
    @Suppress("UNCHECKED_CAST")
    fun <T> view(kind: UShort, initial: T, args: ByteArray = ByteArray(0), read: (ByteArray) -> T): PulledView<T> =
        synchronized(views) {
            views.computeIfAbsent(ViewKey(kind, args.toList())) { key ->
                val answered = opened.remove(key)?.let { started(it, read) }
                PulledView(
                    if (answered == null) initial else answered.first,
                    scope,
                    background,
                    transport,
                    kind,
                    args,
                    read = { bytes -> read(bytes.copied()) },
                    digest = answered?.second,
                    failed = { error -> Log.w(TAG, "pulling the $kind view failed", error) },
                ).also { if (answered == null) it.markDirty() }
            } as PulledView<T>
        }

    /**
     * Emits [event] (an `EventMessage`, written by the typed layer) and
     * returns once the core made its command's change.
     *
     * @throws CoreError.Refused with the phrase to show when the event was refused.
     */
    suspend fun emit(event: ByteArray) {
        try {
            transport.emit(event)
        } catch (failure: ShellFailure) {
            throw CoreError.of(failure)
        }
    }

    /** Reports the app's start, once: when the UI can take the start's work. */
    fun start() = reported("start") { transport.start() }

    /** The app came back to the foreground. */
    fun resume() = reported("resume") { transport.resume() }

    /** The app leaves the foreground: returns once everything pending is written. */
    suspend fun background() = reported("background") { transport.background() }

    private fun markStale(kind: UShort) = synchronized(views) {
        opened.keys.removeAll { it.kind == kind }
        views.forEach { (key, view) -> if (key.kind == kind) view.markDirty() }
    }

    /** The value and the digest [answered] starts its view at; `null` (logged) for bytes [read] or the digest's reader refuse – the view then pulls. */
    private fun <T> started(answered: OpenedView, read: (ByteArray) -> T): Pair<T, ViewDigest>? =
        try {
            read(answered.bytes) to ViewDigest.of(answered.digest)
        } catch (unreadable: RuntimeException) {
            Log.w(TAG, "the open's ${answered.kind} view is unreadable", unreadable)
            null
        }

    private fun show(message: String) {
        Log.w(TAG, message)
        unhandledHeld.value = message
    }

    /** [call] (named [what]), whose failure is shown as one no domain code handled. */
    private inline fun reported(what: String, call: () -> Unit) {
        try {
            call()
        } catch (failure: ShellFailure) {
            show("$what: ${CoreError.of(failure).message}")
        }
    }

    /** A view as the client keeps it: its kind and the bytes of its arguments. */
    private data class ViewKey(val kind: UShort, val args: List<Byte>)

    private companion object {
        const val TAG = "myapp"
    }
}

/**
 * The handed bytes copied onto the heap by the handed buffer itself – not a
 * slice or a duplicate of it, which on Android does not keep the runtime's
 * memory reachable (amboss_shell_ffi's README) –: the typed layer reads the
 * copy, eagerly, and nothing of the buffer is kept.
 */
internal fun ByteBuffer.copied(): ByteArray = ByteArray(remaining()).also { get(it) }

/** How a call to the core ended when it did not answer, read by the typed layer. */
sealed class CoreError(message: String) : Exception(message) {
    /** An event the core refused for a reason the user can answer: the phrase to show where they acted (`phrase.text(context)`). */
    class Refused(val phrase: TextPhrase) : CoreError("refused: $phrase")

    /** Anything else the core answered a call with: a bug, or the outside failing (the store); its message is the core's text of it. */
    class Failed(val error: ProcessingError, message: String) : CoreError(message)

    /** A call the transport did not make – a panic in the core, an input missing –, and why. */
    class NotMade(val reason: String) : CoreError("not made: $reason")

    /** An answer the typed layer could not read: bytes of another build. */
    class Unreadable(val reason: String) : CoreError("unreadable: $reason")

    companion object {
        /** What [failure] stands for, its bytes read by the typed layer. */
        fun of(failure: ShellFailure): CoreError =
            try {
                when (failure) {
                    is ShellFailure.Refused -> Refused(PhraseMessage.fromBytes(failure.phrase).phrase)
                    is ShellFailure.Failed -> ErrorMessage.fromBytes(failure.error).let { Failed(it.error, it.message) }
                    is ShellFailure.NotMade -> NotMade(failure.reason)
                }
            } catch (unreadable: RuntimeException) {
                Unreadable("${failure.message}: $unreadable")
            }
    }
}
