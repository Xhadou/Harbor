package app.harbor.core.streams

import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.system.measureNanoTime

/**
 * Prints how long 1,500 sources take to be read, filtered, scored and ranked: 400 ms or less on a computer, once
 * warm. The limit is far above that, as a computer may be busy and an emulator slow.
 */
class StreamPerformanceTest {
    @Test fun fifteenHundredSourcesAreRankedQuickly() {
        val streams = List(1500) { CorpusFixture.raw[it % CorpusFixture.raw.size].copy(addonId = "addon-${it / CorpusFixture.raw.size}", availability = it.toDouble()) }
        val input = PipelineInput(
            TrustOptions(MediaKind.movie, "Fresh Film", 2024, strict = false),
            ScoreOptions(listOf(DebridSlug.rd), preferredLanguages = listOf("en"), bandwidthMbps = 40.0),
            listOf(DebridHoldings(DebridSlug.rd)),
        )
        var ranked = 0
        val timings = List(8) { measureNanoTime { ranked = StreamPipeline.run(addons = streams, input = input, clock = Golden.clock).picker.all.size } / 1e6 }
        val reading = measureNanoTime { streams.forEach(StreamParser::parse) } / 1e6
        println("PERF 1500 sources, $ranked ranked: first %.0f ms, best %.0f ms, last %.0f ms; reading alone %.0f ms".format(timings[0], timings.min(), timings.last(), reading))
        assertTrue(ranked > 0)
        assertTrue("took ${timings.min()} ms", timings.min() < 5_000)
    }
}
