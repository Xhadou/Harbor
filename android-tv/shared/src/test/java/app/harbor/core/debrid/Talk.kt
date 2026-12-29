package app.harbor.core.debrid

import app.harbor.core.streams.DebridSlug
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

/** In the place of `EpisodeFile.pick`: the file named by season and episode, else the one at the index, else the largest video. */
internal val picker = PickFile { files, fileIdx, episode ->
    val videos = files.indices.filter { DebridCall.isFilm(files[it].name) }
    if (episode?.season != null && episode.episode != null) {
        val at = videos.firstOrNull { Regex("S0*${episode.season}E0*${episode.episode}(?![0-9])", RegexOption.IGNORE_CASE).containsMatchIn(files[it].name) }
        at?.let(PickedFile::At) ?: PickedFile.None("episode-unconfirmed")
    } else if (files.isEmpty()) {
        PickedFile.None("no-video-file")
    } else {
        PickedFile.At(fileIdx?.takeIf { it in files.indices } ?: videos.ifEmpty { files.indices.toList() }.maxBy { files[it].size })
    }
}

/** In the place of `PTT.parse`: enough of it for the names used here. */
internal val reader = ReadName { name ->
    val marks = listOf(Regex("\\bS([0-9]{1,2})(?:E([0-9]{1,3}))?\\b"), Regex("\\b((?:19|20)[0-9]{2})\\b"), Regex("\\b([0-9]{3,4}p)\\b"), Regex("\\.mkv$"))
    val (show, year, resolution) = marks.map { it.find(name) }
    val end = marks.mapNotNull { it.find(name)?.range?.first }.minOrNull() ?: name.length
    NameRead(
        name.take(end).replace('.', ' ').trim(), year?.groupValues?.get(1)?.toInt(), show?.groupValues?.get(1)?.toInt(),
        show?.groupValues?.get(2)?.toIntOrNull(), resolution?.groupValues?.get(1),
    )
}

internal data class TestSource(
    override val infoHash: String? = hash,
    override val fileIdx: Double? = null,
    override val url: String? = null,
    override val externalUrl: String? = null,
    override val filename: String? = null,
    override val sources: List<String>? = null,
    override val size: Double? = null,
    override val seeders: Double? = null,
    override val cached: Map<DebridSlug, Boolean> = emptyMap(),
    override val cacheVerified: Map<DebridSlug, Boolean> = emptyMap(),
    override val inLibrary: Map<DebridSlug, Boolean> = emptyMap(),
    override val hasUncachedMarker: Boolean = false,
    override val isP2p: Boolean = true,
) : DebridSource

internal fun held(vararg by: DebridSlug, size: Double? = null, hash: String = app.harbor.core.debrid.hash) =
    by.associateWith { true }.let { TestSource(infoHash = hash, size = size, cached = it, cacheVerified = it) }
