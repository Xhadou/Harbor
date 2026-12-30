package app.harbor.core.usage

import okhttp3.Call
import okhttp3.Interceptor
import okhttp3.OkHttpClient
import okhttp3.Response
import okhttp3.ResponseBody
import okhttp3.ResponseBody.Companion.asResponseBody
import okio.Buffer
import okio.ForwardingSource
import okio.buffer
import java.net.InetAddress
import java.net.Proxy
import java.net.Socket
import java.time.Instant
import java.time.ZoneId

/**
 * Takes every number of what came and went, from any thread, and hands them on when asked. Adding only adds to a number
 * behind a lock, so it never holds up a film. An app that has no use for it leaves it off (the TV's).
 */
class Meter(private val now: () -> Long = System::currentTimeMillis) {
    /** The film or show something was for, whose watching it was, and in which quality. */
    data class Use(val id: String, val name: String, val poster: String? = null, val profile: String? = null, val quality: String? = null)

    /** What a request's bytes are counted as: its tag, where that is something else than what its client is for. */
    data class Label(val kind: UsageBook.Kind, val use: Use? = null)

    private data class Key(val day: String, val mobile: Boolean, val label: Label)
    private class Sum { var received = 0L; var sent = 0L; var seconds = 0.0 }

    @Volatile var on = false
    /** Whether something goes over the mobile network, by the connection it goes over. */
    @Volatile var isMobile: (Socket?) -> Boolean = { false }
    /** Hosts that count although they are near: a test's own server. */
    @Volatile var near: Set<String> = emptySet()

    private var sums = HashMap<Key, Sum>()
    private var day = ""
    private var from = Long.MAX_VALUE
    private var until = 0L

    fun add(label: Label, received: Long = 0, sent: Long = 0, seconds: Double = 0.0, mobile: Boolean) {
        if (!on || received <= 0 && sent <= 0 && seconds <= 0) return
        val at = now()
        synchronized(this) {
            // The day is asked for once a minute, and at midnight.
            if (at < from || at >= until) {
                val zone = ZoneId.systemDefault()
                day = UsageBook.day(at, zone)
                from = at
                until = minOf(at + 60_000, Instant.ofEpochMilli(at).atZone(zone).toLocalDate().plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli())
            }
            sums.getOrPut(Key(day, mobile, label)) { Sum() }.let { it.received += maxOf(0, received); it.sent += maxOf(0, sent); it.seconds += maxOf(0.0, seconds) }
        }
    }

    /** Everything since the last time. */
    fun take(): List<Pair<UsageBook.Line, UsageBook.Title?>> {
        val all = synchronized(this) { sums.also { sums = HashMap() } }
        return all.map { (k, n) ->
            val use = k.label.use
            UsageBook.Line(k.day, if (k.mobile) UsageBook.Network.mobile else UsageBook.Network.wifi, k.label.kind, use?.id, use?.profile, use?.quality, n.received, n.sent, n.seconds) to
                use?.let { UsageBook.Title(it.name, it.poster) }
        }.sortedWith(compareBy({ it.first.day }, { it.first.kind }, { it.first.title ?: "" }))
    }

    /** Whether bytes from there come over the internet: not from this device, and not from the home network. */
    fun counts(host: String) = host in near || Meter.counts(host)

    companion object {
        val shared = Meter()

        fun counts(host: String): Boolean {
            val name = host.lowercase().trim('[', ']', '.')
            if (name.isEmpty() || name == "localhost" || name.endsWith(".localhost") || name.endsWith(".local")) return false
            // Plex names a server's address in its host: 192-168-1-5.<hash>.plex.direct.
            if (name.endsWith(".plex.direct")) return !isHome(name.substringBefore('.').replace('-', '.'))
            return !isHome(name)
        }

        private val V4 = Regex("""\d{1,3}(\.\d{1,3}){3}""")

        /** An address of this device or of a private network; a name is none, and is never looked up. */
        private fun isHome(name: String): Boolean {
            if (!V4.matches(name) && ':' !in name) return false
            return runCatching { isHome(InetAddress.getByName(name.substringBefore('%'))) }.getOrDefault(false)
        }

        internal fun isHome(a: InetAddress): Boolean {
            val b = a.address
            if (a.isLoopbackAddress || a.isAnyLocalAddress || a.isLinkLocalAddress || a.isSiteLocalAddress && b.size == 4) return true
            return b.size == 16 && b[0].toInt() and 0xfe == 0xfc
        }
    }
}

/** Every client that asks for something is made with this. [kind] is what it asks for where the request's tag doesn't say. */
fun OkHttpClient.Builder.counted(kind: UsageBook.Kind, meter: Meter = Meter.shared): OkHttpClient.Builder = apply {
    networkInterceptors().removeAll { it is Counting }
    addNetworkInterceptor(Counting(Meter.Label(kind), meter))
}

/** This client for one thing in particular. */
fun OkHttpClient.labelled(label: Meter.Label) = Call.Factory { newCall(it.newBuilder().tag(Meter.Label::class.java, label).build()) }

/** What really came: compressed as it was sent, each redirect and each new try by itself, and of a body only what was read of it. */
private class Counting(private val usual: Meter.Label, private val meter: Meter) : Interceptor {
    override fun intercept(chain: Interceptor.Chain): Response {
        val request = chain.request()
        if (!meter.on || !comesFromOutside(chain)) return chain.proceed(request)
        val label = request.tag(Meter.Label::class.java) ?: usual
        // A connection stays on the network it was made on.
        val mobile = meter.isMobile(chain.connection()?.socket())
        val asked = request.method.length + request.url.encodedPath.length + (request.url.encodedQuery?.length ?: 0) + LINE + request.headers.byteCount() + END
        meter.add(label, sent = asked + maxOf(0, request.body?.contentLength() ?: 0), mobile = mobile)
        val answer = chain.proceed(request)
        meter.add(label, received = LINE + answer.message.length + answer.headers.byteCount() + END, mobile = mobile)
        val body = answer.body ?: return answer
        return answer.newBuilder().body(body.counted { meter.add(label, received = it, mobile = mobile) }).build()
    }

    private fun comesFromOutside(chain: Interceptor.Chain): Boolean {
        val host = chain.request().url.host
        if (!meter.counts(host)) return false
        // A name may stand for a server at home; through a proxy only the proxy's address is known.
        val route = chain.connection()?.route() ?: return true
        return host in meter.near || route.proxy.type() != Proxy.Type.DIRECT || route.socketAddress.address?.let { !Meter.isHome(it) } != false
    }

    private fun ResponseBody.counted(came: (Long) -> Unit): ResponseBody = object : ForwardingSource(source()) {
        override fun read(sink: Buffer, byteCount: Long): Long = super.read(sink, byteCount).also { if (it > 0) came(it) }
    }.buffer().asResponseBody(contentType(), contentLength())

    private companion object {
        /** "HTTP/1.1 200 " and the line's end. */
        const val LINE = 15L
        const val END = 2L
    }
}
