package app.harbor.core.streams

import app.harbor.core.picker.SourceTable
import app.harbor.core.picker.TableSource
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.system.measureNanoTime

/**
 * Prints how long 1,500 sources take to be read, filtered, scored and ranked: 400 ms or less on a computer, once
 * warm, and the same list again as it is drawn with the next answer. The limit is far above that, as a computer may be
 * busy and an emulator slow.
 */
class StreamPerformanceTest {
    @Test fun fifteenHundredSourcesAreRankedQuickly() {
        // None is one that was read before.
        fun streams(turn: Int) = List(1500) { CorpusFixture.raw[it % CorpusFixture.raw.size].copy(addonId = "addon-${it / CorpusFixture.raw.size}", availability = it + turn * 10_000.0) }
        val input = PipelineInput(
            TrustOptions(MediaKind.movie, "Fresh Film", 2024, strict = false),
            ScoreOptions(listOf(DebridSlug.rd), preferredLanguages = listOf("en"), bandwidthMbps = 40.0),
            listOf(DebridHoldings(DebridSlug.rd)),
        )
        var ranked = 0
        fun run(all: List<AddonStream>) = measureNanoTime { ranked = StreamPipeline.run(addons = all, input = input, clock = Golden.clock).picker.all.size } / 1e6
        val lists = List(8, ::streams)
        val few = run(streams(9).take(40))
        val timings = lists.map(::run)
        val again = run(lists.last())
        val alone = streams(8).let { all -> measureNanoTime { all.forEach(StreamParser::parse) } / 1e6 }
        println("PERF 40 sources first %.0f ms; 1500 sources, $ranked ranked: %s ms; the same again %.0f ms; read one by one %.0f ms; ${Runtime.getRuntime().availableProcessors()} cores".format(few, timings.joinToString { "%.0f".format(it) }, again, alone))
        // What a list of them is laid out from: the rows apart, the rest on the thread that draws.
        val sources = StreamPipeline.run(addons = lists[0].map { it.copy(url = "https://example.com/${it.availability}.mkv") }, input = input, clock = Golden.clock).picker.all
        lateinit var rows: List<TableSource>
        val reads = List(3) { measureNanoTime { rows = SourceTable.readList(sources, isEpisode = false, isAnime = false) } / 1e6 }
        val lays = List(5) { measureNanoTime { SourceTable.menus(rows, emptyMap()); SourceTable.addons(rows, emptyMap()); SourceTable.listed(rows, emptyMap(), SourceSort.default, null, ranked = true, rank = emptyMap()) } / 1e6 }
        println("PERF ${rows.size} rows read: ${reads.joinToString { "%.0f".format(it) }} ms; laid out: ${lays.joinToString { "%.0f".format(it) }} ms")
        assertTrue(ranked > 0)
        assertTrue("took ${timings.min()} ms", timings.min() < 5_000)
    }
}
