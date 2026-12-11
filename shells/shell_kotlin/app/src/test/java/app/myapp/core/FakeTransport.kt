package app.myapp.core

import ch.smithery.amboss.shell.ShellFailure
import ch.smithery.amboss.shell.ShellNotices
import ch.smithery.amboss.shell.ShellTransport
import ch.smithery.amboss.shell.ViewBytes
import ch.smithery.amboss.shell.ViewDigest
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.receiveAsFlow

/**
 * The core's stand-in behind the transport: answers each event at once –
 * refused with [refusal]'s phrase when it is set –, each view of a kind
 * [setView] set with its bytes, and every other view as one byte, its pulls
 * counted. Each view's bytes are handed as the runtime hands them: a
 * read-only, little-endian buffer over direct memory, [handedMemory]. Its
 * notices are sent by the test.
 */
class FakeTransport : ShellTransport {
    /** The `PhraseMessage` each event is refused with; `null`: none is. */
    @Volatile
    var refusal: ByteArray? = null

    val emitted = CopyOnWriteArrayList<ByteArray>()
    val calls = CopyOnWriteArrayList<String>()

    /** The direct memory the last view's bytes were handed over: the runtime's, writable. */
    @Volatile
    var handedMemory: ByteBuffer? = null
        private set

    private val views = ConcurrentHashMap<UShort, Pair<ByteArray, Long>>()
    private val pulls = ConcurrentHashMap<UShort, Int>()
    private val stale = Channel<UShort>(Channel.UNLIMITED)
    private val unhandled = Channel<String>(Channel.UNLIMITED)

    /** The notices, as `AmbossShellRuntime.listen` hands them. */
    val notices = ShellNotices(stale.receiveAsFlow(), unhandled.receiveAsFlow())

    /** The bytes the view of [kind] holds from now on. */
    fun setView(kind: UShort, bytes: ByteArray) {
        views.compute(kind) { _, held -> bytes to (held?.second ?: 0L) + 1L }
    }

    /** Tells the views of [kind] stale. */
    fun tellStale(kind: UShort) {
        stale.trySend(kind)
    }

    /** Tells a failure no domain code handled. */
    fun tellUnhandled(message: String) {
        unhandled.trySend(message)
    }

    fun pulls(of: UShort): Int = pulls[of] ?: 0

    override fun start() {
        calls += "start"
    }

    override fun resume() {
        calls += "resume"
    }

    override suspend fun background() {
        calls += "background"
    }

    override suspend fun emit(event: ByteArray) {
        emitted += event
        refusal?.let { throw ShellFailure.Refused(it) }
    }

    override suspend fun pull(kind: UShort, args: ByteArray, held: ViewDigest?): ViewBytes? {
        val count = pulls.merge(kind, 1, Int::plus) ?: 1
        val (bytes, version) = views[kind] ?: return ViewBytes(handed(byteArrayOf(count.toByte())), ViewDigest(1, 0))
        val digest = ViewDigest(kind.toLong(), version)
        return if (held == digest) null else ViewBytes(handed(bytes), digest)
    }

    override suspend fun query(query: ByteArray): ByteBuffer = handed(ByteArray(0))

    private fun handed(bytes: ByteArray): ByteBuffer {
        val memory = ByteBuffer.allocateDirect(bytes.size)
        memory.put(bytes)
        memory.rewind()
        handedMemory = memory
        return memory.asReadOnlyBuffer().order(ByteOrder.LITTLE_ENDIAN)
    }
}
