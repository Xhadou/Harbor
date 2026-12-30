package app.harbor.core.playback

import app.harbor.core.usage.Meter
import app.harbor.core.usage.UsageBook
import app.harbor.core.usage.counted
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import okhttp3.Call
import okhttp3.Callback
import okhttp3.ConnectionPool
import okhttp3.Dispatcher
import okhttp3.Headers
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import java.io.Closeable
import java.io.IOException
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.util.concurrent.CancellationException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.math.max
import kotlin.math.min

/** A film on this device. */
class FilmFile(private val channel: FileChannel) : FilmBytes, Closeable {
    override suspend fun read(from: Long, count: Int): ByteArray = withContext(Dispatchers.IO) {
        val left = channel.size() - from
        if (from < 0 || count <= 0 || left <= 0) return@withContext ByteArray(0)
        val out = ByteBuffer.allocate(min(count.toLong(), left).toInt())
        while (out.hasRemaining()) if (channel.read(out, from + out.position()) < 0) break
        out.array().copyOf(out.position())
    }

    override fun close() = channel.close()
}

/**
 * A film on the network, in parts, over connections that stay open: a new one for each picture would take several
 * times as long as the picture itself. What goes wrong is told without the film's address.
 */
class FilmReach private constructor(private val url: HttpUrl, headers: Map<String, String>, agent: String, connections: Int, private val label: Meter.Label?) : FilmBytes, Closeable {
    class Refused(val status: Int) : IOException("refused with $status")

    private val headers = Headers.Builder().apply {
        headers.forEach { (k, v) -> if (k.lowercase() !in OWN) runCatching { set(k, v) } }
        if (get("User-Agent") == null) set("User-Agent", agent)
        set("Accept-Encoding", "identity")
    }.build()
    private val pool = ConnectionPool(connections, 30, TimeUnit.SECONDS)
    private val client = OkHttpClient.Builder().connectionPool(pool)
        .dispatcher(Dispatcher().apply { maxRequests = connections; maxRequestsPerHost = connections })
        .connectTimeout(12, TimeUnit.SECONDS).readTimeout(12, TimeUnit.SECONDS).callTimeout(40, TimeUnit.SECONDS).counted(UsageBook.Kind.other).build()
    /** Where the address led to: asked for again, it would be led there each time. */
    @Volatile private var settled: HttpUrl? = null
    /** How long the film is, from the first answer: not every server minds being asked for more than there is. */
    @Volatile var length: Long? = null
        private set
    @Volatile private var over = false

    /** Ends what is on its way; nothing is read after. */
    override fun close() {
        over = true
        client.dispatcher.cancelAll()
        client.dispatcher.executorService.shutdown()
        // Closing a secure connection writes to it, which Android forbids on the main thread.
        Thread { pool.evictAll() }.start()
    }

    override suspend fun read(from: Long, count: Int): ByteArray {
        val known = settled
        val most = length?.let { min(count.toLong(), it - from).toInt() } ?: count
        if (from < 0 || most <= 0 || from > Long.MAX_VALUE - most) return ByteArray(0)
        return try { ask(known ?: url, from, most) } catch (r: Refused) {
            if (known == null || r.status == 416) throw r
            // Such an address is good for a while only.
            if (settled == known) settled = null
            ask(url, from, most)
        }
    }

    private suspend fun ask(at: HttpUrl, from: Long, count: Int): ByteArray {
        if (over) throw CancellationException("closed")
        val own = at.host == url.host && at.port == url.port && at.scheme == url.scheme
        // A sign-in is for the server it was given for: led elsewhere, OkHttp leaves it out as well.
        val told = if (own) headers else headers.newBuilder().removeAll("Authorization").build()
        val call = client.newCall(Request.Builder().url(at).headers(told).header("Range", "bytes=$from-${from + count - 1}").tag(Meter.Label::class.java, label).build())
        return suspendCancellableCoroutine { c ->
            c.invokeOnCancellation { call.cancel() }
            try {
                call.enqueue(object : Callback {
                    override fun onFailure(call: Call, e: IOException) { c.resumeWithException(if (over) CancellationException("closed") else Unreached(e)) }
                    override fun onResponse(call: Call, response: Response) {
                        val got = runCatching { response.use { take(it, from, count) } }
                        got.fold({ c.resume(it) }, { c.resumeWithException(if (over) CancellationException("closed") else if (it is IOException && it !is Refused) Unreached(it) else it) })
                    }
                })
            } catch (e: RuntimeException) { c.resumeWithException(if (over) CancellationException("closed") else e) }
        }
    }

    private fun take(answer: Response, from: Long, count: Int): ByteArray {
        // A server that doesn't know parts sends the whole film: only its beginning is of use, and never more than was asked for.
        if (answer.code != 206 && !(answer.code == 200 && from == 0L)) throw Refused(answer.code)
        if (length == null) length = answer.header("Content-Range")?.substringAfterLast('/')?.toLongOrNull()?.takeIf { it > 0 }
        if (answer.request.url != url) settled = answer.request.url
        val body = answer.body ?: return ByteArray(0)
        return body.byteStream().most(count, body.contentLength())
    }

    companion object {
        private val OWN = setOf("range", "accept-encoding", "connection", "host")

        /** [connections]: how many it keeps open, and reads over, at once. [label]: what it is counted as. Null where the address is no server's. */
        fun of(address: String, headers: Map<String, String>, agent: String, connections: Int = 6, label: Meter.Label? = null): FilmReach? =
            address.toHttpUrlOrNull()?.let { FilmReach(it, headers, agent, connections, label) }
    }
}

/** The network broke; the words of the system's own error would name the server. */
class Unreached(why: IOException) : IOException(why.javaClass.simpleName)

/** So many bytes at most; room is made as they come, not for as many as somebody says there are. */
private fun InputStream.most(count: Int, said: Long): ByteArray {
    var out = ByteArray(if (said in 0..count) said.toInt() else min(count, 256 shl 10))
    var have = 0
    while (have < count) {
        if (have == out.size) {
            if (have.toLong() == said) break
            out = out.copyOf(min(count.toLong(), max(out.size * 2L, 64L shl 10)).toInt())
        }
        val n = read(out, have, out.size - have)
        if (n < 0) break
        have += n
    }
    return if (have == out.size) out else out.copyOf(have)
}
