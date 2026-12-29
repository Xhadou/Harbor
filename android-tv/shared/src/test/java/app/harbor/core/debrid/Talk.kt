package app.harbor.core.debrid

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.StreamParser
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest

internal val hash = "ab".repeat(20)
internal val quick = DebridPause { }

internal fun answer(status: Int, body: String = "") = MockResponse().setResponseCode(status).setBody(body)

/**
 * A server on this computer that stands in for every service: it answers in turn, by "METHOD path"
 * (the query left out); the last one stays.
 */
internal class Talk(answers: Map<String, List<MockResponse>>) : AutoCloseable {
    class Sent(val method: String, val url: String, val headers: Map<String, String>, val body: String)

    private val left = answers.mapValues { it.value.toMutableList() }
    private val server = MockWebServer()
    val sent = CopyOnWriteArrayList<Sent>()
    val paths: List<String> get() = sent.map { "${it.method} /${it.url.substringAfter("//").substringAfter('/').substringBefore('?')}" }

    private val client: OkHttpClient
    val http: DebridHttp
    val running: Int get() = client.dispatcher.runningCallsCount()

    init {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                sent += Sent(request.method!!, request.getHeader("X-Asked") + request.path, request.headers.toMultimap().mapValues { it.value.last() }, request.body.readUtf8())
                return synchronized(left) {
                    val list = left["${request.method} ${request.path!!.substringBefore('?')}"] ?: return answer(404, "{}")
                    if (list.size > 1) list.removeAt(0) else list[0]
                }
            }
        }
        server.start()
        // The clients name the real services; only the connection goes elsewhere.
        client = OkHttpClient.Builder().addInterceptor { chain ->
            val asked = chain.request().url
            val here = asked.newBuilder().scheme("http").host(server.hostName).port(server.port).build()
            chain.proceed(chain.request().newBuilder().url(here).header("X-Asked", "${asked.scheme}://${asked.host}").build())
        }.build()
        http = DebridHttp(client)
    }

    override fun close() = server.shutdown()
}

internal fun talk(vararg answers: Pair<String, String>) = Talk(answers.associate { it.first to listOf(answer(200, it.second)) })

/** Nobody is there. */
internal fun unreachable(): DebridHttp = DebridHttp(
    OkHttpClient.Builder().addInterceptor { throw java.io.IOException("no route to ${it.request().url}") }.connectTimeout(1, TimeUnit.SECONDS).build(),
)

internal fun <T> Talk.asks(work: suspend CoroutineScope.(DebridHttp) -> T): T = use { runBlocking { withTimeout(20_000) { work(http) } } }

internal suspend fun code(work: suspend () -> Any?): String? = try {
    work()
    null
} catch (f: DebridFailure) {
    f.code
} catch (r: DebridDesk.Refused) {
    r.code
}

/** A torrent as an addon names it, read as the list of sources reads it. */
internal fun torrent(name: String = "Torrentio", hash: String = app.harbor.core.debrid.hash, seeders: Int? = 40, size: Double? = null, vararg by: DebridSlug): ParsedStream {
    val title = "Film.2020.1080p.WEB-DL.x264" + seeders?.let { "\n\uD83D\uDC64 $it" }.orEmpty()
    val p = StreamParser.parse(AddonStream("a", "A", name = name, title = title, infoHash = hash))
    return p.copy(size = size, cached = p.cached + by.associateWith { true }, cacheVerified = by.associateWith { true })
}

internal fun held(vararg by: DebridSlug, size: Double? = null, hash: String = app.harbor.core.debrid.hash) = torrent(hash = hash, size = size, by = by)
