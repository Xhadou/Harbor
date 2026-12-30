package app.harbor.core.downloads

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.StreamParser
import app.harbor.core.streams.Tier
import app.harbor.tv.Meta
import app.harbor.tv.Video
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

@OptIn(ExperimentalCoroutinesApi::class)
class SeasonDownloadTest {
    @get:Rule val tmp = TemporaryFolder()

    private class Fetcher : FetchesFiles {
        override fun start(request: FetchRequest): Flow<FetchStep> = flow { emit(FetchStep.Finished(5)) }
        override suspend fun resume(id: String, file: String, wanted: () -> Boolean): Flow<FetchStep>? = null
        override fun pause(id: String) {}
        override fun cancel(id: String) {}
        override suspend fun info(file: String) = FileInfo(false, false, file)
        override suspend fun delete(file: String) {}
    }

    private inner class Host : DownloadHost {
        override var owner: String? = "a"
        override val place = DownloadPlace(tmp.newFolder())
        override val fetcher: FetchesFiles = Fetcher()
        override val way = MutableStateFlow(DownloadNet.Way.wifi)
        override fun free() = 10_000_000_000L
        override suspend fun sources(item: DownloadItem) = emptyList<AddonStream>()
    }

    private val show = Meta(id = "tt5", type = "series", name = "Show")
    private val season = (1..4).map { Video(id = "tt5:1:$it", season = 1, episode = it) }

    private fun source(url: String): ParsedStream = StreamParser.parse(AddonStream("x", "Addon", title = "Show S01 1080p", url = url))

    private class Sources(private val best: (Video) -> ScoredStream?) : SeasonHost {
        override var who: String? = "a"
        override suspend fun sources() = emptyList<ScoredStream>()
        override suspend fun hasServices() = false
        override suspend fun fileName(pack: ParsedStream, episode: app.harbor.core.streams.EpisodeHint): String? = null
        override suspend fun bestSource(episode: Video) = best(episode)
    }

    private fun scored(url: String) = ScoredStream(source(url), 1.0, emptyList(), Tier.entries.first())

    @Test fun eachEpisodeByItselfAndThoseWithNoneAreCounted() = runTest {
        val center = DownloadCenter(Host(), this)
        val host = Sources { v -> scored("https://h.example/${v.episode}.mkv").takeIf { v.episode < 4 } }
        val save = SeasonDownload(host, center, show, season, this)
        save.takeEach()
        advanceUntilIdle()
        assertFalse(save.shown.value.each)
        assertEquals(listOf(1, 2, 3), center.items().mapNotNull { it.episode }.sorted())
        assertEquals("Queued 3 of 4 episodes.", save.shown.value.note)
    }

    @Test fun theRestIsLeftWhereAnotherProfileCameIn() = runTest {
        val center = DownloadCenter(Host(), this)
        var host: Sources? = null
        host = Sources { v -> host!!.who = "b"; scored("https://h.example/${v.episode}.mkv") }
        val save = SeasonDownload(host, center, show, season, this)
        save.takeEach()
        advanceUntilIdle()
        assertEquals(0, center.items().size)
        assertFalse(save.shown.value.each)
    }

    @Test fun aPackNeedsAServiceAndSaysSoWhereNothingWasTaken() = runTest {
        val save = SeasonDownload(Sources { null }, DownloadCenter(Host(), this), show, season, this)
        val pack = source("https://h.example/pack.mkv")
        save.take(pack)
        advanceUntilIdle()
        assertEquals("No downloadable episode files were found in this season package. Pick another package.", save.shown.value.note)
        assertFalse(pack in save.shown.value.taken)
    }
}
