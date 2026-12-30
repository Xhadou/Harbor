package app.harbor.core.subtitles

import app.harbor.core.streams.JS
import app.harbor.core.usage.UsageBook
import app.harbor.core.usage.counted
import kotlinx.coroutines.suspendCancellableCoroutine
import okhttp3.Call
import okhttp3.Callback
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.util.TimeZone
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.math.ceil
import kotlin.math.max

/** A GET. Its address can hold a key, so it is never printed. */
class SubtitleRequest(val url: String, val headers: Map<String, String> = emptyMap()) {
    override fun toString() = "SubtitleRequest"
}

class SubtitleAnswer(val status: Int = 200, headers: Map<String, String> = emptyMap(), val body: ByteArray) {
    val headers: Map<String, String> = headers.entries.associate { it.key.lowercase() to it.value }
    val ok: Boolean get() = status in 200..299
    fun header(name: String): String? = headers[name]

    /** How long a provider wants to be left alone, in seconds (rateLimitDelaySeconds). */
    fun pause(nowMs: Long = System.currentTimeMillis()): Double {
        val now = nowMs / 1000.0
        val r = header("retry-after")?.let(JS::trim)
        if (!r.isNullOrEmpty()) {
            r.toDoubleOrNull()?.let { if (it >= 0) return max(1.0, ceil(it)) }
            val d = runCatching { ZonedDateTime.parse(r, DateTimeFormatter.RFC_1123_DATE_TIME).toEpochSecond() * 1000.0 }.getOrNull()
                ?: JS.parseDate(r, TimeZone.getTimeZone("UTC"))
            if (d != null) return max(1.0, ceil(d / 1000 - now))
        }
        val v = (header("ratelimit-reset") ?: header("x-ratelimit-reset"))?.toDoubleOrNull()
        if (v != null && v >= 0) {
            val s = if (v > 10_000_000_000) v / 1000 else v
            return max(1.0, ceil(if (s > 1_000_000_000) s - now else s))
        }
        return 30.0
    }
}

/** Why a subtitle could not be used. No message holds an address. */
sealed class SubtitleProblem(name: String) : Exception(name) {
    class Unreachable : SubtitleProblem("unreachable")
    class TooLarge : SubtitleProblem("tooLarge")
    class BadArchive : SubtitleProblem("badArchive")
    class NoSubtitle : SubtitleProblem("noSubtitle")
    class Unreadable : SubtitleProblem("unreadable")
    class NoLines : SubtitleProblem("noLines")
    /** An add-on that translates on demand is still at it. */
    class Translating : SubtitleProblem("translating")
    /** Its service gives no more for now. */
    class Limited : SubtitleProblem("limited")
}

/**
 * The network as the subtitle providers use it: answers with their headers, a limit on their size, and redirects
 * that can't carry a key elsewhere or lead into the viewer's own network.
 */
interface SubtitleHTTP {
    suspend fun get(request: SubtitleRequest, timeout: Double, limit: Int, local: Boolean): SubtitleAnswer
    /** Answers come from a test's own server, whose address is this machine's. */
    val isStandIn: Boolean get() = false
}

/** `standIn`: for test runs, every provider's host answered by one local server, which gets the host as the first part of the path. */
class OkHttpSubtitleHTTP(private val standIn: String? = null) : SubtitleHTTP {
    override val isStandIn: Boolean get() = standIn != null

    override suspend fun get(request: SubtitleRequest, timeout: Double, limit: Int, local: Boolean): SubtitleAnswer {
        var address = request.url
        val asked = address.toHttpUrlOrNull()
        if (standIn != null && asked != null && SubtitleAddress.isPublic(asked.host)) {
            address = standIn + "/" + asked.host + asked.encodedPath + (asked.encodedQuery?.let { "?$it" } ?: "")
        }
        var url: HttpUrl = address.toHttpUrlOrNull() ?: throw SubtitleProblem.Unreachable()
        var headers = request.headers
        val client = base.newBuilder().callTimeout((timeout * 1000).toLong(), TimeUnit.MILLISECONDS).build()
        repeat(8) {
            val call = client.newCall(Request.Builder().url(url).apply { headers.forEach { (k, v) -> header(k, v) } }.build())
            var next: HttpUrl? = null
            val answer = call.read(limit) { r ->
                if (r.code !in listOf(301, 302, 303, 307, 308)) return@read null
                val to = r.header("Location")?.let { url.resolve(it) } ?: return@read null
                if (!(local || standIn != null || SubtitleAddress.isPublic(to.host)) || (url.isHttps && !to.isHttps)) return@read null
                next = to
                SubtitleAnswer(r.code, body = ByteArray(0))
            }
            val to = next ?: return answer
            if (to.host != url.host || to.port != url.port || to.scheme != url.scheme) headers = headers.filterKeys { it.equals("User-Agent", true) }
            url = to
        }
        throw SubtitleProblem.Unreachable()
    }

    /** `turn` may answer in the body's place. */
    private suspend fun Call.read(limit: Int, turn: (Response) -> SubtitleAnswer?): SubtitleAnswer = suspendCancellableCoroutine { done ->
        done.invokeOnCancellation { cancel() }
        enqueue(object : Callback {
            // What the system says of itself names the address, which can hold a key.
            override fun onFailure(call: Call, e: IOException) = done.resumeWithException(SubtitleProblem.Unreachable())
            override fun onResponse(call: Call, response: Response) {
                val result = runCatching {
                    response.use { r ->
                        turn(r) ?: run {
                            val body = r.body!!
                            if (body.contentLength() > limit) throw SubtitleProblem.TooLarge()
                            val out = ByteArrayOutputStream()
                            val chunk = ByteArray(64 * 1024)
                            val from = body.byteStream()
                            while (true) {
                                val n = from.read(chunk)
                                if (n < 0) break
                                out.write(chunk, 0, n)
                                if (out.size() > limit) throw SubtitleProblem.TooLarge()
                            }
                            SubtitleAnswer(r.code, r.headers.names().associateWith { r.header(it)!! }, out.toByteArray())
                        }
                    }
                }
                result.fold({ done.resume(it) }, { done.resumeWithException(it as? SubtitleProblem ?: SubtitleProblem.Unreachable()) })
            }
        })
    }

    private companion object {
        val base = OkHttpClient.Builder().followRedirects(false).followSslRedirects(false).counted(UsageBook.Kind.film).build()
    }
}

/** `runCatching` that lets a cancelled coroutine stay cancelled. */
internal inline fun <T> runCatchingSubtitle(work: () -> T): T? = try {
    work()
} catch (e: kotlin.coroutines.cancellation.CancellationException) {
    throw e
} catch (_: Exception) {
    null
}
