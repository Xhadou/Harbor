package app.harbor.core.downloads

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.StreamParser
import app.harbor.tv.Meta
import app.harbor.tv.Video
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

@OptIn(ExperimentalCoroutinesApi::class)
class DownloadTest {
    @get:Rule val tmp = TemporaryFolder()

    /** Writes nothing but the finished file's name; `answer` says what comes of each try. */
    private class Fake : FetchesFiles {
        val asked = mutableListOf<FetchRequest>()
        var going: String? = null
        var answer: (FetchRequest, Int) -> Flow<FetchStep> = { _, _ -> flow { emit(FetchStep.Started(0, 100)); emit(FetchStep.Finished(100)) } }
        override fun start(request: FetchRequest): Flow<FetchStep> {
            asked += request
            return answer(request, asked.size)
        }
        override suspend fun resume(id: String, file: String, wanted: () -> Boolean): Flow<FetchStep>? =
            if (going == id) flow { emit(FetchStep.Finished(7)) } else null
        override fun pause(id: String) {}
        override fun cancel(id: String) {}
        override suspend fun info(file: String) = java.io.File(file).let { FileInfo(it.exists(), it.isFile, it.path) }
        override suspend fun delete(file: String) { java.io.File(file).delete() }
    }

    private inner class Host(override val fetcher: Fake = Fake()) : DownloadHost {
        override var owner: String? = "a"
        override val place = DownloadPlace(tmp.newFolder())
        override val way = MutableStateFlow(DownloadNet.Way.wifi)
        var room = 10_000_000_000L
        var fresh = emptyList<AddonStream>()
        override fun free() = room
        override suspend fun sources(item: DownloadItem) = fresh
    }

    private val film = Meta(id = "tt1", type = "movie", name = "Film", releaseInfo = "2020")

    private fun source(url: String? = "https://h.example/a/Film.mkv", size: Double? = 1_000_000.0): ParsedStream =
        StreamParser.parse(AddonStream("x", "Addon", title = "Film 1080p", url = url, behaviorHints = AddonStream.BehaviorHints(filename = "Film.mkv", videoSize = size)))

    @Test fun savedKeptAndSeenByItsOwnProfileOnly() = runTest {
        val host = Host()
        val center = DownloadCenter(host, this)
        assertNull(center.save(film, null, "tt1", source()))
        advanceUntilIdle()
        assertEquals(DownloadItem.Status.done, center.items().single().status)
        assertEquals(1, host.place.kept().size)
        host.owner = "b"
        assertTrue(center.items().isEmpty())
        // A child, or nobody.
        host.owner = null
        assertNotNull(center.save(film, null, "tt1", source()))
        assertEquals(1, center.all.value.size)
        host.owner = "a"
        assertEquals(1, DownloadCenter(host, this).items().size)
        center.follow(signedIn = true, roster = setOf("b"))
        assertTrue(center.all.value.isEmpty())
    }

    @Test fun piecesAndNoRoomAreRefusedWithTheReason() = runTest {
        val host = Host()
        val center = DownloadCenter(host, this)
        assertEquals(FetchTrouble.Pieces().words, center.save(film, null, "tt1", source("https://h.example/v/index.m3u8")))
        assertEquals(FetchTrouble.Pieces().words, center.save(film, null, "tt1", source("https://h.example/v/manifest.mpd?x=1")))
        host.room = DownloadRoom.RESERVE + 999_999
        assertEquals(FetchTrouble.NoRoom().words, center.save(film, null, "tt1", source()))
        host.room += 1
        assertNull(center.save(film, null, "tt1", source()))
        advanceUntilIdle()
        assertTrue(FetchTrouble.of(200, "application/vnd.apple.mpegurl", 1L shl 20, ByteArray(0)) is FetchTrouble.Pieces)
    }

    @Test fun aLinkThatRanOutIsAskedForAgain() = runTest {
        val host = Host()
        host.fetcher.answer = { _, n -> flow { if (n == 1) throw AddressGone(410); emit(FetchStep.Finished(5)) } }
        host.fresh = listOf(source("https://h.example/b/Film.mkv").stream)
        val center = DownloadCenter(host, this)
        center.save(film, null, "tt1", source())
        advanceUntilIdle()
        assertEquals(listOf("https://h.example/a/Film.mkv", "https://h.example/b/Film.mkv"), host.fetcher.asked.map { it.url })
        assertEquals(DownloadItem.Status.done, center.items().single().status)
    }

    @Test fun oneUnderWayGoesOnAfterARestart() = runTest {
        val host = Host()
        host.fetcher.answer = { _, _ -> flow { emit(FetchStep.Started(0, 100)); CompletableDeferred<Unit>().await() } }
        val first = TestScope(testScheduler)
        val before = DownloadCenter(host, first)
        before.save(film, null, "tt1", source())
        advanceUntilIdle()
        val id = before.items().single().id
        host.fetcher.going = id
        val after = DownloadCenter(host, this)
        after.follow(signedIn = true, roster = setOf("a"))
        advanceUntilIdle()
        assertEquals(DownloadItem.Status.done, after.items().single().status)
        assertEquals(1, host.fetcher.asked.size)
        first.coroutineContext[kotlinx.coroutines.Job]!!.cancel()
    }

    @Test fun whatBeganByItselfWaitsForRoomUnderTheLimit() = runTest {
        var limit = 1_500_000L
        val fetcher = Fake()
        val host = object : DownloadHost by Host(fetcher) {
            override fun fits(item: DownloadItem, used: Long) = used + item.room <= limit
        }
        val center = DownloadCenter(host, this)
        fun add(id: String, auto: Boolean) = center.add(film.copy(id = id), null, id, source("https://h.example/$id/Film.mkv"), auto = auto)!!
        fetcher.answer = { _, _ -> flow { emit(FetchStep.Started(0, 1_000_000)); emit(FetchStep.Finished(1_000_000)) } }
        val first = add("tt1", auto = true)
        advanceTimeBy(100)
        val second = add("tt2", auto = true)
        val byHand = add("tt3", auto = false)
        advanceTimeBy(5_000)
        assertEquals(setOf(second), center.held.value)
        assertEquals("what was picked is never held back", setOf(first, byHand), center.items().filter { it.status == DownloadItem.Status.done }.mapTo(HashSet()) { it.id })
        assertEquals(2, fetcher.asked.size)
        limit = 3_000_000
        advanceUntilIdle()
        assertTrue(center.held.value.isEmpty())
        assertTrue(center.items().all { it.status == DownloadItem.Status.done })
    }

    @Test fun oneThatIsLongerThanItsSourceSaidGoesBackToWaiting() = runTest {
        var limit = 1_500_000L
        val fetcher = Fake()
        val stop = CompletableDeferred<Unit>()
        val host = object : DownloadHost by Host() {
            override val fetcher = object : FetchesFiles by fetcher { override fun pause(id: String) { stop.complete(Unit) } }
            override fun fits(item: DownloadItem, used: Long) = used + item.room <= limit
        }
        fetcher.answer = { _, n -> flow { emit(FetchStep.Started(0, 2_000_000)); if (n == 1) { stop.await(); emit(FetchStep.Cancelled(0)) } else emit(FetchStep.Finished(2_000_000)) } }
        val center = DownloadCenter(host, this)
        val id = center.add(film, null, "tt1", source(size = null), auto = true)!!
        advanceTimeBy(5_000)
        assertEquals(setOf(id), center.held.value)
        assertEquals(DownloadItem.Status.downloading, center.items().single().status)
        limit = 3_000_000
        advanceUntilIdle()
        assertEquals(DownloadItem.Status.done, center.items().single().status)
    }

    @Test fun aPressMakesItThePersonsOwn() = runTest {
        val host = Host()
        host.fetcher.answer = { _, n -> flow { emit(FetchStep.Started(0, 100)); if (n == 1) emit(FetchStep.Cancelled(10)) else emit(FetchStep.Finished(100)) } }
        val center = DownloadCenter(object : DownloadHost by host { override fun fits(item: DownloadItem, used: Long) = !item.auto || item.received == 0L }, this)
        val id = center.add(film, null, "tt1", source(), auto = true)!!
        advanceTimeBy(100)
        center.pause(id)
        advanceUntilIdle()
        assertTrue(center.items().single().auto)
        center.resume(id)
        advanceUntilIdle()
        assertTrue(!center.items().single().auto)
        assertEquals(DownloadItem.Status.done, center.items().single().status)
    }

    @Test fun watchedIsNotedAndKept() = runTest {
        val host = Host()
        val center = DownloadCenter(host, this)
        val id = center.add(film, null, "tt1", source())!!
        advanceUntilIdle()
        center.watched(setOf(id), 7)
        advanceUntilIdle()
        assertEquals(7L, host.place.kept().single().watchedAt)
        center.watched(setOf(id), null)
        assertNull(center.items().single().watchedAt)
    }

    @Test fun whatAHeaderCantHoldIsLeftOut() {
        val hints = kotlinx.serialization.json.Json.parseToJsonElement("""{"request":{"Referer":"https://a.example/","X-Bad":"a\r\nHost: b","":"x","X-ü":"y"}}""")
        val s = AddonStream("x", "Addon", url = "https://h.example/f.mkv", behaviorHints = AddonStream.BehaviorHints(proxyHeaders = hints as kotlinx.serialization.json.JsonObject))
        assertEquals(mapOf("Referer" to "https://a.example/"), DownloadSource.headers(s))
    }

    @Test fun mobileDataIsOffAtFirstAndThreeGoPerServer() = runTest {
        assertEquals(DownloadNet.Wait.wifi, DownloadNet.wait(DownloadNet.Way.mobile, DownloadNet.mayUseMobileData(null)))
        assertNull(DownloadNet.wait(DownloadNet.Way.mobile, DownloadNet.mayUseMobileData("true")))
        val turns = HostTurns()
        var now = 0
        var most = 0
        repeat(5) { i ->
            launch { turns.turn("https://h.example/$i") { now++; most = maxOf(most, now); delay(10); now-- } }
        }
        advanceUntilIdle()
        assertEquals(3, most)
    }

    @Test fun givenUpAfterFourBreaksOrThreeStarts() {
        var t = FetchTries()
        repeat(4) { t = (t.broke(heard = true, keptPart = true) as FetchTries.Next.Again).tries }
        assertTrue((t.broke(true, true) as FetchTries.Next.GiveUp).why is FetchTrouble.Network)
        assertTrue((FetchTries(starts = 3).broke(true, false) as FetchTries.Next.GiveUp).why is FetchTrouble.BreaksOff)
    }

    @Test fun aSeasonWithoutAPackIsSavedEpisodeByEpisode() = runTest {
        val host = Host()
        val center = DownloadCenter(host, this)
        val show = Meta(id = "tt2", type = "series", name = "Show")
        val season = (1..3).map { Video(id = "tt2:1:$it", season = 1, episode = it) }
        val asks = object : SeasonHost {
            override val who = "a"
            override suspend fun sources() = emptyList<app.harbor.core.streams.ScoredStream>()
            override suspend fun hasServices() = false
            override suspend fun fileName(pack: ParsedStream, episode: app.harbor.core.streams.EpisodeHint): String? = null
            override suspend fun bestSource(episode: Video) = if (episode.episode == 3) null else app.harbor.core.streams.ScoredStream(
                source("https://h.example/e${episode.episode}.mkv"), 1.0, emptyList(), app.harbor.core.streams.Tier.entries.first(),
            )
        }
        val saving = SeasonDownload(asks, center, show, season, this)
        saving.load()
        assertEquals(emptyList<Any>(), saving.shown.value.packs)
        saving.takeEach()
        advanceUntilIdle()
        assertEquals(2, center.items().size)
        assertEquals("Queued 2 of 3 episodes.", saving.shown.value.note)
        assertTrue(!saving.shown.value.each)
    }

    @Test
    fun `nothing said of a download is nothing at all, from the right too`() {
        assertEquals("", DownloadWords.joined(listOf(null, " "), mirrored = true))
        assertEquals("", DownloadWords.joined(emptyList(), mirrored = false))
        assertEquals("a · b", DownloadWords.joined(listOf("a", null, "b"), mirrored = false))
        assertEquals("\u200F\u2068a\u2069 · \u2068b\u2069", DownloadWords.joined(listOf("a", "b"), mirrored = true))
        assertEquals("\u200F\u20684K\u2069 · \u200F15 غ.ب", DownloadWords.joined(listOf("4K", "15 غ.ب"), mirrored = true))
    }
}
