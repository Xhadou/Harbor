package app.harbor.phone

import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.snapshots.Snapshot
import app.harbor.core.debrid.DebridCenter
import app.harbor.core.debrid.DebridDesk
import app.harbor.core.debrid.DebridEntry
import app.harbor.core.debrid.DebridFailure
import app.harbor.core.debrid.DebridService
import app.harbor.core.debrid.keyField
import app.harbor.core.downloads.DownloadCenter
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.downloads.DownloadSource
import app.harbor.core.picker.Addon
import app.harbor.core.picker.HTTPClient
import app.harbor.core.picker.HTTPRequest
import app.harbor.core.picker.HTTPResponse
import app.harbor.core.picker.PickDebrid
import app.harbor.core.picker.PlayableHere
import app.harbor.core.picker.PlayedSource
import app.harbor.core.picker.SourceTable
import app.harbor.core.picker.TableSource
import app.harbor.core.picker.Unreachable
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.EpisodeHint
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.SourceSort
import app.harbor.core.streams.StreamParser
import app.harbor.core.streams.Tier
import app.harbor.phone.base.AutoPick
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.base.Way
import app.harbor.phone.pages.PageRests
import app.harbor.phone.pages.search.LinkDesk
import app.harbor.phone.player.OpenFailure
import app.harbor.phone.player.PlaybackRequest
import app.harbor.phone.sources.PastedLinks
import app.harbor.phone.sources.SourceCenter
import app.harbor.phone.sources.SourceDesk
import app.harbor.phone.sources.SourceFinder
import app.harbor.phone.sources.SourceHost
import app.harbor.phone.sources.SourceOpener
import app.harbor.phone.sources.SourceOrder
import app.harbor.phone.sources.SourceSaves
import app.harbor.phone.sources.SourceSeason
import app.harbor.phone.sources.SourceStart
import app.harbor.phone.sources.SourceWords
import app.harbor.phone.sources.fileLines
import app.harbor.tv.Meta
import app.harbor.tv.Video
import app.harbor.tv.addonBase
import java.util.concurrent.CountDownLatch
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The iPhone's SourcesTests, and what the phone's own opener does with a source. */
class SourcesTest {
    private fun source(words: String, addon: String = "Ember", torrent: Boolean = false, held: Boolean = false): ScoredStream {
        val s = AddonStream(
            addon.lowercase(), addon, name = words, title = words, addonUrl = "https://${addon.lowercase()}.example",
            infoHash = if (torrent) "a".repeat(40) else null, url = if (torrent) null else "https://example.com/${words.hashCode()}.mkv",
        )
        val p = StreamParser.parse(s)
        return ScoredStream(if (held) p.copy(cached = p.cached + (DebridSlug.tb to true)) else p, 0.0, emptyList(), Tier.rough)
    }
    private fun rows(s: List<ScoredStream>): List<TableSource> = SourceTable.readList(s, isEpisode = false, isAnime = false)
    private val torbox = PickDebrid(DebridSlug.tb, "TorBox", true)

    // A row's words

    @Test fun aRowSaysQualityPictureAndSoundSizeAndOrigin() {
        val w = SourceWords.of(rows(listOf(source("Film.2024.2160p.REMUX.DV.Atmos 18.4 GB", torrent = true, held = true)))[0], listOf(torbox))
        assertEquals("4K", w.quality)
        assertTrue(w.picture, w.picture.startsWith("Dolby Vision · ") && "Atmos" in w.picture)
        assertEquals("18.4 GB · Remux · TorBox", w.origin)
    }

    @Test fun aRowThatSaysNothingIsStillARow() {
        val w = SourceWords.of(rows(listOf(source("Something")))[0], emptyList())
        assertEquals(SourceWords("Unknown quality", "", "Ember"), w)
    }

    @Test fun aRowSaysHowSoonItPlaysAndWhoSharesIt() {
        fun start(s: ScoredStream, services: List<Pair<DebridSlug, String>>, queuedOn: String? = null) = SourceStart.of(s.parsed, services, queuedOn)
        val torbox = listOf(DebridSlug.tb to "TorBox")
        val words = "Film 1080p WEB-DL 4.1 GB 👤 41"
        assertEquals(SourceStart(SourceStart.Kind.Held, "Instant", "Cached on TorBox", "41 seeders"), start(source(words, torrent = true, held = true), torbox))
        assertEquals("Not cached yet", start(source(words, torrent = true), torbox).words)
        assertEquals("Queued on TorBox", start(source(words, torrent = true), torbox, "TorBox").words)
        assertEquals("P2P", start(source(words, torrent = true), emptyList()).words)
        // An addon's own link: it plays, unless the addon says that it must be fetched first.
        assertEquals(SourceStart(SourceStart.Kind.Link, "Instant", null, "41 seeders"), start(source(words), emptyList()))
        assertFalse(start(source("[TB download] $words"), emptyList()).atOnce)
        assertNull(start(source("Something"), emptyList()).seeders)
    }

    @Test fun aFilesNameBreaksAfterItsDots() {
        assertEquals("Film.\u200B2024.\u200B1080p.mkv", source("Film.2024.1080p.mkv").parsed.fileLines)
        assertEquals("Film.\u200BDDP5.1.\u200BAtmos-QUAY.mkv", source("Film.DDP5.1.Atmos-QUAY.mkv").parsed.fileLines)
        assertEquals("Something", source("Something").parsed.fileLines)
    }

    @Test fun whatAServiceHasToFetchFirstSaysSo() {
        val w = SourceWords.of(rows(listOf(source("Film 1080p WEB-DL 4.1 GB", torrent = true)))[0], listOf(torbox))
        assertEquals("4.1 GB · WEB-DL · Ember · Not cached yet", w.origin)
    }

    // The order

    @Test fun theBestMatchIsOnTopOfTheRest() {
        val all = listOf(source("A 720p"), source("B 1080p"), source("C 2160p"))
        val list = rows(all)
        val now = SourceOrder.bestFirst(list, all[2], SourceSort.default)
        assertEquals(listOf(all[2], all[0], all[1]), now.rows.map { it.source })
        assertEquals(list[2].id, now.best)
    }

    @Test fun anOrderSomebodyChoseIsLeftAlone() {
        val all = listOf(source("A 720p"), source("C 2160p"))
        val list = rows(all)
        val now = SourceOrder.bestFirst(list, all[1], SourceSort.sizeDesc)
        assertEquals(list, now.rows)
        assertNull(now.best)
        assertEquals(list, SourceOrder.bestFirst(list, null, SourceSort.default).rows)
    }

    @Test fun aFilterKeepsWhatFitsAndLetsGoOfTheBestThatDoesNot() {
        val all = listOf(source("A 720p"), source("B 1080p"), source("C 2160p"))
        val list = rows(all)
        val fits = SourceTable.listed(list, mapOf(SourceTable.Dim.resolution to "1080p"), SourceSort.default, null, ranked = true, rank = emptyMap())
        assertEquals(listOf(all[1]), fits.map { it.source })
        assertNull(SourceOrder.bestFirst(fits, all[2], SourceSort.default).best)
        assertEquals(listOf("4K", "1080p", "720p"), SourceTable.menus(list, emptyMap()).first { it.key == SourceTable.Dim.resolution }.options.map { it.value })
    }

    // A search

    private val film = SourcesRequest(Meta(id = "local:1", type = "movie", name = "Film"), "local:1")
    private val looking = film.copy(auto = AutoPick(best = true))

    private open class Host(override val addons: List<Addon>, override var settings: JsonObject? = null, override val kid: Boolean = false) : SourceHost() {
        override val profile = "me"
        val played = mutableListOf<PlaybackRequest>()
        override fun play(r: PlaybackRequest) { played += r }
        override fun change(field: String, value: JsonElement) { settings = JsonObject(settings.orEmpty() + (field to value)) }
        override suspend fun search(type: String, words: String) = if (type == "movie") listOf(Meta(id = "tt1", type = "movie", name = "Dune", releaseInfo = "2021")) else emptyList()
    }

    private class Web(private val answer: suspend (String) -> String?) : HTTPClient {
        val sent = mutableListOf<String>()
        override suspend fun send(request: HTTPRequest): HTTPResponse {
            sent += request.url
            return HTTPResponse(200, answer(request.url.substringAfter("https://").substringBefore('.')) ?: throw Unreachable())
        }
    }

    private fun CoroutineScope.center(addons: Map<String, String?>, gate: CompletableDeferred<Unit>? = null, settings: JsonObject? = null): Pair<SourceCenter, Web> {
        val web = Web { name -> if (name == "slow") gate?.await(); addons[name]?.let { """{"streams":[$it]}""" } }
        val host = Host(addons.keys.sorted().map { Addon("https://$it.example", it, listOf(Addon.Resource("stream", null, null)), it) }, settings)
        return SourceCenter(host, this, web) to web
    }

    /** It opens in a browser, so it can't start by itself. */
    private fun page(n: Int) = """{"name":"Film 1080p","title":"Film 2024 1080p WEB-DL","externalUrl":"https://example.com/$n"}"""
    private fun file(n: Int, words: String = "1080p") = """{"name":"Film $words","title":"Film 2024 $words WEB-DL","url":"https://example.com/$n.mkv"}"""

    /** The profile's own order is by addon, as on the Mac. */
    private val byQuality = JsonObject(mapOf("streamSort" to JsonPrimitive("quality")))

    private suspend fun until(state: () -> String = { "" }, so: () -> Boolean) {
        withTimeoutOrNull(20_000) { while (!so()) delay(10) } ?: throw AssertionError("not so after 20 s: ${state()}")
    }
    private fun run(block: suspend CoroutineScope.() -> Unit) = runBlocking { block(); coroutineContext.cancelChildren() }

    @Test fun nothingToPickByItselfOpensTheList() = run {
        for ((found, count) in listOf(page(1) to 1, "" to 0)) {
            val (c, web) = center(mapOf("fast" to found))
            val f = SourceFinder(looking, c)
            assertEquals(SourceFinder.Stage.Looking, f.stage)
            var played = false
            f.search { _, _ -> played = true }
            assertEquals(SourceFinder.Stage.List, f.stage)
            assertFalse(played)
            assertEquals(count, f.rows.size)
            assertTrue(web.sent.any { "/stream/" in it })
        }
    }

    @Test fun theBestStartsByItselfWithTheOthersBehindIt() = run {
        val (c, _) = center(mapOf("fast" to file(1) + "," + file(2, "2160p")), settings = byQuality)
        val f = SourceFinder(looking, c)
        var said: Pair<ScoredStream, List<ScoredStream>>? = null
        f.search { pick, others -> said = pick to others }
        assertEquals("https://example.com/2.mkv", said?.first?.stream?.url)
        assertEquals(1, said?.second?.size)
        assertEquals(SourceFinder.Stage.Looking, f.stage)
    }

    @Test fun aSearchThatGivesUpShowsTheListWhileTheRestStillComes() = run {
        val gate = CompletableDeferred<Unit>()
        val (c, _) = center(mapOf("fast" to page(1), "slow" to page(2)), gate)
        val f = SourceFinder(looking, c)
        val search = launch { f.search() }
        until { f.desk.pending == listOf("slow") }
        assertEquals(SourceFinder.Stage.Looking, f.stage)
        f.leaveToViewer()
        until { f.stage == SourceFinder.Stage.List }
        assertFalse(f.desk.done)
        gate.complete(Unit)
        search.join()
        assertEquals(SourceFinder.Stage.List, f.stage)
        assertEquals(2, f.rows.size)
    }

    /** "No sources found" is said once everybody has answered, not before and not while they are asked anew. */
    @Test fun thereAreNoneOnlyOnceAllHaveAnswered() = run {
        val gate = CompletableDeferred<Unit>()
        val (c, _) = center(mapOf("fast" to "", "slow" to ""), gate)
        val f = SourceFinder(film, c)
        val search = launch { f.search() }
        until { f.desk.pending == listOf("slow") }
        assertTrue(f.stage == SourceFinder.Stage.List && f.rows.isEmpty() && !f.none)
        gate.complete(Unit)
        search.join()
        assertTrue(f.none)
        f.turn += 1
        val again = launch(start = CoroutineStart.UNDISPATCHED) { f.search() }
        assertFalse(f.none)
        again.join()
        assertTrue(f.none)
    }

    @Test fun anAddonThatDoesNotAnswerIsNamed() = run {
        val (c, _) = center(mapOf("fast" to file(1), "gone" to null))
        val f = SourceFinder(film, c)
        f.search()
        assertEquals(listOf("gone"), f.desk.failures.map { it.name })
        assertEquals(1, f.rows.size)
    }

    @Test fun rowsAreHeldWhileSomebodyReadsFurtherDown() = run {
        val gate = CompletableDeferred<Unit>()
        val (c, _) = center(mapOf("fast" to file(1), "slow" to file(2, "2160p")), gate, byQuality)
        val f = SourceFinder(film, c)
        val search = launch { f.search() }
        until { f.desk.found.raw == 1 }
        f.take()
        f.state.holding = true
        gate.complete(Unit)
        search.join()
        assertEquals(listOf("https://example.com/1.mkv", "https://example.com/2.mkv"), f.rows.map { it.source.stream.url })
        f.state.holding = false
        f.change(asked = false)
        assertEquals("https://example.com/2.mkv", f.rows[0].source.stream.url)
        assertEquals(f.rows[0].id, f.best)
    }

    /** Every number of rows the page is drawn with, as Android tells the page of a change. */
    private fun CoroutineScope.drawn(f: SourceFinder): List<Int> {
        val sizes = mutableListOf<Int>()
        val told = Snapshot.registerGlobalWriteObserver { launch { Snapshot.sendApplyNotifications() } }
        launch { try { snapshotFlow { f.rows.size }.collect { sizes += it } } finally { told.dispose() } }
        return sizes
    }

    private val kinds = listOf("2160p REMUX DV HDR TrueHD Atmos", "2160p WEB-DL HDR10 DDP5.1", "1080p BluRay x265 DTS", "1080p WEB-DL x264 AAC", "720p HDTV x264")
    private fun many(addon: Int) = (0 until 150).joinToString(",") { file(addon * 1000 + it, "${kinds[it % kinds.size]}-G$it") }

    private fun CoroutineScope.ten(here: () -> PlayableHere? = { null }): Pair<SourceFinder, List<CompletableDeferred<Unit>>> {
        val gates = List(10) { CompletableDeferred<Unit>() }
        val web = Web { name -> name.drop(1).toInt().let { gates[it].await(); """{"streams":[${many(it)}]}""" } }
        val host = Host(List(10) { Addon("https://a$it.example", "a$it", listOf(Addon.Resource("stream", null, null)), "a$it") })
        return SourceFinder(film, SourceCenter(host, this, web, here = here)) to gates
    }

    @Test fun fifteenHundredSourcesAreListedOnceForEveryAddonThatAnswers() = run {
        val (f, gates) = ten()
        val sizes = drawn(f)
        val lists = mutableSetOf<List<TableSource>>()
        val search = launch { f.search() }
        until { f.desk.pending.size == 10 }
        for ((n, gate) in gates.withIndex()) {
            gate.complete(Unit)
            // The first show at once, and each one's before the next has answered.
            until({ "answer ${n + 1}: ${f.rows.size} listed, ${f.desk.found.raw} found, ${f.desk.pending.size} awaited" }) { f.rows.size == (n + 1) * 150 }
            lists += f.state.all
        }
        search.join()
        delay(50)
        lists += f.state.all
        assertEquals(List(11) { it * 150 }, sizes)
        // The end, with nothing new, makes no list.
        assertEquals(10, lists.size)
        assertTrue(f.over && f.state.all.all { it.playable.plays })
    }

    /** Reading a long list takes longer than the next addon needs to answer. */
    @Test fun aListThatIsBeingReadIsShownThoughMoreComes() = run {
        val slow = CountDownLatch(1)
        val (f, gates) = ten { slow.await(); null }
        val sizes = drawn(f)
        val search = launch { f.search() }
        until { f.desk.pending.size == 10 }
        gates[0].complete(Unit)
        until { f.desk.found.raw == 150 }
        delay(50)
        gates[1].complete(Unit)
        until { f.desk.found.raw == 300 }
        assertEquals(0, f.rows.size)
        slow.countDown()
        until { f.rows.size == 300 }
        delay(20)
        assertEquals(listOf(0, 150, 300), sizes)
        search.cancel()
    }

    @Test fun answersInARushAreListedTogether() = run {
        val (f, gates) = ten()
        val sizes = drawn(f)
        val search = launch { f.search() }
        until { f.desk.pending.size == 10 }
        gates.forEach { it.complete(Unit) }
        search.join()
        delay(50)
        assertEquals(1500, sizes.last())
        assertTrue("drawn ${sizes.size - 1} times", sizes.size in 2..6)
    }

    /** One service that lists what it holds only after `slow`; what it is asked for it has once `said` is. */
    private fun slowDebrid(slow: CompletableDeferred<Unit>, said: CompletableDeferred<Unit>? = null): DebridCenter {
        val service = object : DebridService {
            override val slug = DebridSlug.tb
            override suspend fun account() = throw DebridFailure("x")
            override suspend fun cached(hashes: List<String>) = if (said == null) emptySet() else { said.await(); hashes.toSet() }
            override suspend fun library(): List<DebridEntry> { slow.await(); return emptyList() }
            override suspend fun link(hash: String, fileIdx: Int?, episode: EpisodeHint?) = throw DebridFailure("x")
        }
        return DebridCenter(CoroutineScope(SupervisorJob() + Dispatchers.Default), { "me" }, { if (it == DebridSlug.tb.keyField) "made up" else null }) { DebridDesk(listOf(service)) }
    }

    /** What the services hold may take its time: the last addon's sources don't. */
    @Test fun theLastAnswerDoesNotWaitForTheServices() = run {
        val slow = CompletableDeferred<Unit>()
        val web = Web { name -> if (name == "b") delay(60); """{"streams":[${file(if (name == "b") 2 else 1)}]}""" }
        val host = object : Host(listOf("a", "b").map { Addon("https://$it.example", it, listOf(Addon.Resource("stream", null, null)), it) }) {
            override val debrids = slowDebrid(slow)
        }
        val f = SourceFinder(film, SourceCenter(host, this, web))
        val search = launch { f.search() }
        until { f.rows.size == 2 }
        assertFalse(f.desk.done)
        slow.complete(Unit)
        search.join()
        assertEquals(2, f.rows.size)
    }

    // Play and the addon of last time

    private val known = SourcesRequest(Meta(id = "tt5", type = "movie", name = "Film"), "tt5", auto = AutoPick(last = true, best = true))

    /** These addons, asked for `known`, and the source it was last played from. */
    private fun CoroutineScope.lastFrom(addon: String, words: String, names: List<String>, debrids: DebridCenter? = null, answer: suspend (String) -> String): SourceCenter {
        val host = object : Host(names.map { Addon("https://$it.example", it, listOf(Addon.Resource("stream", null, null)), it) }) {
            override val debrids = debrids ?: super.debrids
        }
        val c = SourceCenter(host, this, Web { """{"streams":[${answer(it)}]}""" })
        c.history.note(PlayedSource.of(source(words, addon).parsed), "me", "tt5", null, null, locks = false)
        return c
    }

    private suspend fun plays(f: SourceFinder): Pair<ScoredStream?, Double> {
        val began = System.nanoTime()
        var pick: ScoredStream? = null
        withTimeout(20_000) { f.search { s, _ -> pick = s } }
        return pick to (System.nanoTime() - began) / 1e9
    }

    @Test fun theAddonOfLastTimeIsNotWaitedForWithoutEnd() = run {
        val c = lastFrom("last", "Film 2024 2160p WEB-DL", listOf("last", "quick")) { if (it == "last") awaitCancellation() else file(1) }
        val f = SourceFinder(known, c)
        val watch = launch { until { f.desk.awaited == "last" } }
        val (pick, took) = plays(f)
        assertTrue(watch.isCompleted)
        assertEquals("https://example.com/1.mkv", pick?.stream?.url)
        assertTrue("$took s", took in 4.5..7.0)
        // It is what this video was played from, and the title keeps its own source.
        c.play(pick!!, known, null, emptyList(), f.desk.standsIn)
        SourceOpener(c).plays((c.host as Host).played.single())
        assertEquals("quick" to "last", c.playedSource(known)?.addonId to c.history.last("me", "tt5")?.addonId)
    }

    /** What the services hold: waited for a little, and not at all where the source of last time is there. */
    @Test fun aSlowServiceDoesNotHoldUpWhatCanStart() = run {
        for ((last, most) in listOf("Film 2024 1080p WEB-DL" to 1.5, "Film 2024 2160p WEB-DL" to 4.0)) {
            val c = lastFrom("quick", last, listOf("quick"), slowDebrid(CompletableDeferred())) { file(1) }
            val (pick, took) = plays(SourceFinder(known, c))
            assertEquals("https://example.com/1.mkv", pick?.stream?.url)
            assertTrue("$took s", took < most)
        }
    }

    @Test fun aServiceThatTakesLongToSayWhatItHoldsDoesNotHoldUpTheSearch() = run {
        val torrent = """{"name":"Film 2160p","title":"Film 2024 2160p WEB-DL","infoHash":"${"a".repeat(40)}"}"""
        val c = lastFrom("gone", "Film 720p", listOf("quick", "never"), slowDebrid(CompletableDeferred(), CompletableDeferred())) { if (it == "never") awaitCancellation() else file(1) + "," + torrent }
        val (pick, took) = plays(SourceFinder(known, c))
        assertEquals("https://example.com/1.mkv", pick?.stream?.url)
        assertTrue("$took s", took < 5.5)
        // Nothing but what the service holds can start: its answer counts when it comes.
        val said = CompletableDeferred<Unit>()
        val d = lastFrom("gone", "Film 720p", listOf("quick", "never"), slowDebrid(CompletableDeferred(), said)) { if (it == "never") awaitCancellation() else torrent }
        launch { delay(4_500); said.complete(Unit) }
        val (late, after) = plays(SourceFinder(known, d))
        assertEquals("a".repeat(40), late?.stream?.infoHash)
        assertTrue("$after s", after in 4.0..7.0)
    }

    @Test fun whoAsksForTheListWhileTheServicesTakeLongSeesIt() = run {
        val slow = CompletableDeferred<Unit>()
        val torrent = """{"name":"Film 2160p","title":"Film 2024 2160p WEB-DL","infoHash":"${"a".repeat(40)}"}"""
        val f = SourceFinder(known, lastFrom("gone", "Film 720p", listOf("quick"), slowDebrid(slow)) { torrent })
        val search = launch { f.search() }
        until { f.desk.asked == 1 && f.desk.pending.isEmpty() }
        delay(100)
        f.leaveToViewer()
        until { f.rows.size == 1 }
        assertFalse(f.desk.done)
        slow.complete(Unit)
        search.join()
        assertTrue(f.over && f.rows.size == 1)
    }

    @Test fun nobodyIsSaidToBeWaitedForOnceTheyHaveAnswered() = run {
        val gate = CompletableDeferred<Unit>()
        val c = lastFrom("last", "Film 2024 2160p WEB-DL", listOf("last", "never")) { if (it == "last") gate.await() else awaitCancellation(); "" }
        val f = SourceFinder(known, c)
        val search = launch { f.search() }
        until { f.desk.awaited == "last" }
        gate.complete(Unit)
        until { f.desk.pending == listOf("never") }
        assertNull(f.desk.awaited)
        search.cancel()
    }

    @Test fun sourcesThatComeWithTheDetailsAreListedAndNoAddonIsAsked() = run {
        val own = Addon("https://own.example", "Own", listOf(Addon.Resource("stream", null, null)), "org.own")
        val stream = AddonStream("", "", name = "HD", url = "https://example.com/own.mkv")
        val listed = Meta(id = "own:9", type = "movie", name = "Something else", released = "2020-01-01", origin = own.origin)
        val details = listed.copy(videos = listOf(Video(id = "own:9", streams = listOf(stream))))
        val web = Web { """{"streams":[${file(1)}]}""" }
        val host = object : Host(listOf(own)) { override suspend fun meta(title: Meta): Meta? = details }
        val c = SourceCenter(host, this, web)
        val f = SourceFinder(SourcesRequest(listed, listed.id), c)
        f.search()
        assertEquals(listOf("https://example.com/own.mkv" to "Own"), f.rows.map { it.source.stream.url to it.addonName })
        assertEquals(emptyList<String>(), web.sent.filter { "/stream/" in it })
        // An episode is found by its own id, and without any the addons are asked.
        val show = Meta(id = "own:s", type = "series", name = "Own show", origin = own.origin, videos = listOf(
            Video(id = "own:s:1", season = 1, episode = 1, streams = listOf(stream)), Video(id = "own:s:2", season = 1, episode = 2)))
        for ((v, url) in show.videos.zip(listOf("https://example.com/own.mkv", "https://example.com/1.mkv"))) {
            val e = SourceFinder(SourcesRequest(show, v.id, v), c)
            e.search()
            assertEquals(listOf(url), e.rows.map { it.source.stream.url })
        }
    }

    /** What follows the "?" can be the addon's sign-in: it is part of the address, and of whose title it is. */
    @Test fun anAddonWithASignInInItsAddressIsKnownByItsTitlesAndAskedRight() = run {
        fun installed(prefix: String) = Json.parseToJsonElement("""{"transportUrl":"https://own.example/manifest.json?key=k","manifest":{"id":"org.own","name":"Own","types":["movie"],"resources":[{"name":"stream","types":["movie"],"idPrefixes":["$prefix"]}]}}""")
        val own = Addon.of(installed("own:"))!!
        assertEquals("the title's page and the picker name it alike", Addon.origin(addonBase("https://own.example/manifest.json?key=k")), own.origin)
        val stream = AddonStream("", "", name = "HD", url = "https://example.com/own.mkv")
        val listed = Meta(id = "own:9", type = "movie", name = "Something else", released = "2020-01-01", origin = Addon.origin(addonBase("https://own.example/manifest.json?key=k")))
        var details = listed.copy(videos = listOf(Video(id = "own:9", streams = listOf(stream))))
        val web = Web { """{"streams":[${file(1)}]}""" }
        val host = object : Host(listOf(own)) { override suspend fun meta(title: Meta): Meta? = details }
        val f = SourceFinder(SourcesRequest(listed, listed.id), SourceCenter(host, this, web))
        f.search()
        assertEquals(listOf("https://example.com/own.mkv" to "Own"), f.rows.map { it.source.stream.url to it.addonName })
        details = listed
        SourceFinder(SourcesRequest(listed, listed.id), SourceCenter(host, this, web)).search()
        assertEquals(listOf("https://own.example/stream/movie/own:9.json?key=k"), web.sent.filter { "/stream/" in it }.map { it.replace("%3A", ":") })
    }

    /** An anime addon counts its entry from 1, though it may be the show's second season. */
    @Test fun anEntrysEpisodeIsAskedForWhereItAired() = run {
        val web = Web { """{"streams":[${file(1)}]}""" }
        val addon = Addon("https://any.example", "any", listOf(Addon.Resource("stream", listOf("series"), listOf("tt"))), "any")
        val v = Video(id = "kitsu:7:3", season = 1, episode = 3, imdbSeason = 2, imdbEpisode = 5)
        val entry = Meta(id = "kitsu:7", type = "series", name = "Entry", imdb_id = "tt9", videos = listOf(v))
        val host = object : Host(listOf(addon)) { override suspend fun meta(title: Meta): Meta? = entry }
        SourceFinder(SourcesRequest(entry, v.id, v), SourceCenter(host, this, web)).search()
        val asked = web.sent.filter { "/stream/" in it }.map { it.replace("%3A", ":") }
        assertTrue("$asked", asked.any { "tt9:2:5" in it })
        assertFalse("$asked", asked.any { "tt9:1:3" in it })
    }

    /** Straight after a film its page still goes: a sheet that came up then filled the screen. */
    @Test fun afterAFilmTheSheetWaitsForThePage() = runTest {
        val page = PageRests()
        page.follow(film = false)
        assertTrue(page.rests)
        page.follow(film = true)
        assertFalse(page.rests)
        // Another film before the moment is over.
        val soon = launch { page.follow(film = false) }
        delay(200)
        soon.cancelAndJoin()
        delay(1_000)
        assertFalse(page.rests)
        val began = testScheduler.currentTime
        page.follow(film = false)
        assertTrue(page.rests && testScheduler.currentTime - began >= 400)
    }

    @Test fun anOrderIsUsedAtOnceAndKeptWithTheProfile() = run {
        val (c, _) = center(mapOf("fast" to file(1)))
        val f = SourceFinder(film, c)
        f.search()
        f.state.sort(SourceSort.sizeDesc)
        assertEquals(SourceSort.sizeDesc, f.state.sort)
        assertEquals(JsonPrimitive(SourceSort.sizeDesc.text), c.host.settings?.get("sourceSort"))
        assertTrue(f.state.narrows)
    }

    @Test fun whoHasNobodyToAskIsLedToAddons() {
        assertEquals(SourceFinder.Stage.Nobody, SourceFinder.ends(0, saved = false, findsNothing = true, mayAdd = true))
        // A child can't add one, and what is saved plays without.
        assertEquals(SourceFinder.Stage.List, SourceFinder.ends(0, saved = false, findsNothing = true, mayAdd = false))
        assertEquals(SourceFinder.Stage.List, SourceFinder.ends(0, saved = true, findsNothing = true, mayAdd = true))
    }

    @Test fun aProfileWithoutAddonsAndAChildWithoutThem() = run {
        for (kid in listOf(false, true)) {
            val f = SourceFinder(film, SourceCenter(Host(emptyList(), kid = kid), this, Web { null }))
            f.search()
            assertEquals(if (kid) SourceFinder.Stage.List else SourceFinder.Stage.Nobody, f.stage)
        }
    }

    /** A web page leads anywhere: a child is offered none, and none opens. */
    @Test fun aChildIsOfferedNoWebPage() = run {
        for (kid in listOf(false, true)) {
            val host = Host(listOf(Addon("https://a.example", "a", listOf(Addon.Resource("stream", null, null)), "a")), kid = kid)
            suspend fun found(streams: String) = SourceFinder(film, SourceCenter(host, this, Web { """{"streams":[$streams]}""" })).also { it.search() }
            val f = found(page(1) + "," + file(2))
            assertEquals(if (kid) listOf(false) else listOf(false, true), f.rows.map { it.opensPage }.sorted())
            assertEquals(kid, found(page(1)).none)
            val pressed = rows(listOf(ScoredStream(StreamParser.parse(AddonStream("a", "A", externalUrl = "HTTPS://example.com/1")), 0.0, emptyList(), Tier.rough)))[0]
            assertEquals(if (kid) null else "HTTPS://example.com/1", f.page(pressed))
            assertNull(f.page(rows(listOf(ScoredStream(StreamParser.parse(AddonStream("a", "A", externalUrl = "intent://x")), 0.0, emptyList(), Tier.rough)))[0]))
        }
    }

    // Playing

    @Test fun playLooksForItselfOnlyWhereTheSettingsLetIt() = run {
        for (quick in listOf(true, false)) {
            val (c, _) = center(emptyMap(), settings = JsonObject(mapOf("instantPlay" to JsonPrimitive(quick))))
            val way = Way()
            c.launch(film, way)
            assertEquals(if (quick) SourceFinder.Stage.Looking else SourceFinder.Stage.List, SourceFinder(way.sources!!, c).stage)
        }
    }

    @Test fun aTorrentWithoutAServiceIsNotOpened() = run {
        val (c, _) = center(emptyMap())
        val f = SourceFinder(film, c)
        assertFalse(f.allows(rows(listOf(source("Film 1080p", torrent = true)))[0]))
        assertEquals("direct-torrent-disabled", f.trouble)
        assertTrue(f.allows(rows(listOf(source("Film 1080p")))[0]))
        assertNull(f.trouble)
    }

    private val four = Video(id = "tt9:2:4", title = "Four", season = 2, episode = 4)
    private val show = Meta(id = "tt9", type = "series", name = "Show")

    @Test fun theChosenSourceIsWhatIsPlayedFromWhereItWasLeft() = run {
        val (c, _) = center(emptyMap())
        val all = listOf(source("Show S02E04 1080p"), source("Show S02E04 2160p", addon = "Lantern"))
        c.play(all[1], SourcesRequest(show, four.id, four, startMs = 90_000), null, all)
        val now = (c.host as Host).played.single()
        assertEquals("tt9" to "tt9:2:4", now.title.id to now.videoId)
        assertEquals(all[1].parsed, now.source.raw)
        assertEquals("Lantern", now.source.addon)
        assertEquals(90_000L, now.startMs)
        assertEquals(four, now.episode)
        assertTrue(now.auto)
        assertEquals(2, now.others.size)
    }

    @Test fun aLinkIsOpenedWithWhatItsServerWantsToBeTold() = run {
        val (c, _) = center(emptyMap())
        val asks = JsonObject(mapOf("request" to JsonObject(mapOf("Referer" to JsonPrimitive("https://a.example/"), "X-Bad" to JsonPrimitive("a\r\nb: c")))))
        val s = StreamParser.parse(AddonStream("a", "A", url = "https://example.com/f.mkv", behaviorHints = AddonStream.BehaviorHints(proxyHeaders = asks)))
        val r = c.request(s, film, null)
        val now = SourceOpener(c).open(r.source, r, false)
        assertEquals("https://example.com/f.mkv", now.url)
        assertEquals(setOf("Referer", "User-Agent"), now.headers.keys)
    }

    @Test fun whatCanNotBeOpenedSaysWhy() = run {
        val (c, _) = center(emptyMap())
        suspend fun why(s: AddonStream): OpenFailure {
            val r = c.request(StreamParser.parse(s), film, null)
            return try { SourceOpener(c).open(r.source, r, false); throw AssertionError("opened") } catch (e: OpenFailure) { e }
        }
        assertTrue(why(AddonStream("a", "A", infoHash = "b".repeat(40))).wantsService)
        assertEquals("This is a YouTube link, not a video file. Open it in a browser instead.", why(AddonStream("a", "A", ytId = "x")).words)
        assertEquals("This addon isn't fully configured. Open its setup page and finish the wizard.", why(AddonStream("a", "A", url = "#")).words)
        assertEquals("This stream has no playable source.", why(AddonStream("a", "A")).words)
    }

    @Test fun whatWasPassedOverOrBrokeIsRemembered() = run {
        val (c, _) = center(emptyMap())
        val s = source("Film 1080p")
        val known = SourcesRequest(Meta(id = "tt5", type = "movie", name = "Film"), "tt5")
        val r = c.request(s.parsed, known, null)
        val o = SourceOpener(c)
        o.broke(r)
        assertTrue(c.failed.has(s.stream))
        o.plays(r)
        assertFalse(c.failed.has(s.stream))
        assertTrue(c.playedSource(known) != null)
        o.passedOver(r, "placeholder", clip = true)
        assertTrue(c.dead.list.has(s.stream))
        assertNull(c.playedSource(known))
    }

    @Test fun thePlayersListGrowsAndNamesNoAddress() = run {
        val (c, _) = center(mapOf("fast" to file(1) + "," + page(3)))
        val r = c.request(source("Film 720p").parsed, film, null)
        val lists = mutableListOf<List<app.harbor.phone.player.FilmSource>>()
        SourceOpener(c).sources(r).collect { lists += it }
        assertEquals(1, lists.last().size)
        assertEquals("fast", lists.last()[0].addon)
        assertFalse("example.com" in lists.last()[0].title + lists.last()[0].detail)
    }

    // Pasted links

    @Test fun aPastedVideoPlaysUnderItsFilesName() = run {
        val (c, _) = center(emptyMap())
        val l = PastedLinks(c)
        l.typed("https://user:word@files.example/The%20Film.mkv?k=1")
        l.play()
        val now = (c.host as Host).played.single()
        assertEquals("The Film.mkv", now.title.name)
        assertFalse("word" in now.title.id + now.videoId + now.source.title + now.source.detail)
    }

    @Test fun aPastedTorrentIsNamedAndNeedsAService() = run {
        val (c, _) = center(emptyMap())
        val l = PastedLinks(c)
        l.typed("magnet:?xt=urn:btih:${"c".repeat(40)}&dn=Dune.2021.1080p.WEB-DL")
        until { l.match != null }
        assertEquals("tt1", l.match?.title?.id)
        l.play()
        until { l.phase is LinkDesk.Phase.Failed }
        assertEquals("Add a debrid provider in Settings first.", (l.phase as LinkDesk.Phase.Failed).words)
        l.typed("dune")
        assertNull(l.link)
        assertNull(l.match)
        assertEquals(LinkDesk.Phase.Idle, l.phase)
    }

    // What is saved

    private fun kept(owner: String) = DownloadItem("d", "local:1", "movie", "Film", "local:1", DownloadSource(url = "https://example.com/old.mkv", addon = "a"), "/none", 0, owner = owner)

    @Test fun aDownloadIsAskedForWithItsOwnersSourcesAlone() = run {
        val (c, web) = center(mapOf("a" to file(1)))
        val saves = SourceSaves { if (it == "me") c else null }
        assertEquals(listOf("https://example.com/1.mkv"), saves.sources(kept("me")).map { it.url })
        val asked = web.sent.size
        assertTrue(runCatching { saves.sources(kept("another")) }.exceptionOrNull() is DownloadCenter.NeedsApp)
        assertEquals(asked, web.sent.size)
    }

    @Test fun anEpisodeOfASeasonIsSavedFromAFileThatCanBeHad() = run {
        val one = Video(id = "local:9:1:1", season = 1, episode = 1)
        val words = "Show S01E01 1080p WEB-DL"
        val (c, _) = center(mapOf("a" to """{"name":"$words","title":"$words","externalUrl":"https://example.com/page"},{"name":"$words","title":"$words","url":"https://example.com/e1.mkv"}"""))
        val season = SourceSeason(c, SourcesRequest(Meta(id = "local:9", type = "series", name = "Show"), one.id, one, download = true, season = listOf(one)))
        assertEquals("https://example.com/e1.mkv", season.bestSource(one)?.parsed?.stream?.url)
        assertFalse(season.hasServices())
    }
}
