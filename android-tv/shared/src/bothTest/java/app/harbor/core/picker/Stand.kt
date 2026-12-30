package app.harbor.core.picker

import app.harbor.core.Fixtures
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.CorpusFixture
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.StreamParser
import app.harbor.core.streams.Tier
import app.harbor.core.streams.get
import app.harbor.core.streams.list
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicLong

/** Canned answers by request; every request is kept to look at. */
internal class StubHTTP(private val answer: suspend (HTTPRequest) -> HTTPResponse) : HTTPClient {
    val sent = CopyOnWriteArrayList<HTTPRequest>()

    override suspend fun send(request: HTTPRequest): HTTPResponse {
        sent += request
        return answer(request)
    }
}

/** A clock a test moves by hand. */
internal class TestClock(start: Long = 1_700_000_000_000) {
    private val t = AtomicLong(start)
    val read: () -> Long = t::get
    fun advance(ms: Long) { t.addAndGet(ms) }
}

internal fun json(text: String): JsonElement = Json.parseToJsonElement(text)
internal fun settings(text: String): JsonObject = json(text) as JsonObject

internal fun source(s: AddonStream, tier: Tier = Tier.sd): ScoredStream = ScoredStream(StreamParser.parse(s), 0.0, emptyList(), tier)

/** What picker-table.json was made from: every second source of the corpus, and some written for it. */
internal object TableFixture {
    val file: JsonElement by lazy { Fixtures.json("picker-table") }
    val sources: List<ScoredStream> by lazy {
        (CorpusFixture.raw.filterIndexed { i, _ -> i % 2 == 0 } + file["written"].list().map(AddonStream::of)).map { source(it) }
    }

    fun rows(g: JsonElement): List<TableSource> {
        val from = (g["from"] as kotlinx.serialization.json.JsonPrimitive).content.toInt()
        val urls = g["urls"]?.takeIf { it is kotlinx.serialization.json.JsonArray }?.list()
        val part = sources.subList(from, minOf(from + 90, sources.size)).mapIndexed { i, s ->
            val url = (urls?.get(i) as? kotlinx.serialization.json.JsonPrimitive)?.takeIf { it.isString }?.content
            s.copy(parsed = s.parsed.copy(stream = s.stream.copy(addonUrl = url)))
        }
        return SourceTable.read(part, isEpisode = g["isEpisode"].toString() == "true", isAnime = g["isAnime"].toString() == "true")
    }
}
