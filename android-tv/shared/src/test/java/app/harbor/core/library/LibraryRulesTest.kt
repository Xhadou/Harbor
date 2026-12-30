package app.harbor.core.library

import app.harbor.tv.LibItem
import app.harbor.tv.LibState
import app.harbor.tv.Meta
import app.harbor.tv.Video
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private class Memory : LocalStore {
    val map = HashMap<String, String>()
    override fun string(key: String) = map[key]
    override fun set(value: String, key: String) { map[key] = value }
    override fun remove(key: String) { map.remove(key) }
}

private class Writes : WatchedWriter {
    val writes = ArrayList<List<Pair<Int, Int>>>()
    val forgotten = ArrayList<String>()
    var arrives = true
    override suspend fun episodes(m: Meta, episodes: List<Pair<Int, Int>>, on: Boolean) = arrives.also { writes += episodes }
    override suspend fun film(m: Meta, on: Boolean) = arrives
    override suspend fun forgetPlace(ids: List<String>, dropped: Boolean) = arrives.also { forgotten += ids }
}

class LibraryRulesTest {
    private val show = Meta(
        id = "tt1", type = "series",
        videos = listOf(0 to 1, 1 to 1, 1 to 2, 2 to 1, 2 to 2, 2 to 3).map { (s, e) ->
            Video(id = "tt1:$s:$e", season = s, episode = e, released = if (e == 3) "2999-01-01T00:00:00.000Z" else "2020-01-01T00:00:00.000Z")
        },
    )

    @Test fun aSeasonUpToHereAndAllReleasedAreOneWriteEach() = runBlocking {
        val w = Writes()
        val desk = WatchingDesk(w)
        desk.season(show, 2, true)
        desk.upTo(show, show.videos[3])
        desk.allReleased(show)
        assertEquals(listOf(listOf(2 to 1, 2 to 2), listOf(1 to 1, 1 to 2, 2 to 1), listOf(1 to 1, 1 to 2, 2 to 1, 2 to 2)), w.writes)
    }

    @Test fun aDroppedShowLeavesContinueWatching() = runBlocking {
        val w = Writes()
        assertNull(drop(listOf("tt1", "kitsu:2", "tt1"), w) { emptyList() })
        assertEquals(listOf("tt1", "kitsu:2"), w.forgotten)
        w.arrives = false
        assertTrue(drop(listOf("tt1"), w) { error("not asked") }!!.notSaved)
    }

    @Test fun collectionsStopAtTheirLimitsAndKeepWhatIsNotKnown() {
        val store = Memory()
        store.map[MyCollections.sharedKey] = """[{"id":"a","name":"A","colour":"red","items":[]}]"""
        var n = 0
        val c = MyCollections(store, newId = { "id${n++}" })
        c.rename("a", "B")
        assertTrue("\"colour\":\"red\"" in store.map[MyCollections.sharedKey]!!)
        repeat(MyCollections.most - 1) { c.create("c$it") }
        assertEquals(MyCollections.Failure.full, runCatching { c.create("one more") }.exceptionOrNull().let { (it as MyCollections.Refused).failure })
        repeat(MyCollections.mostItems) { c.add(TitleCollection.Item("tt$it", "movie"), "a") }
        assertTrue(runCatching { c.add(TitleCollection.Item("ttx", "movie"), "a") }.isFailure)
        assertEquals(MyCollections.mostItems, c.collection("a")!!.items.size)
    }

    @Test fun anUnreadableDocumentIsNeverWrittenOver() {
        val store = Memory().apply { map[MyCollections.sharedKey] = "{}" }
        assertTrue(runCatching { MyCollections(store).create("x") }.isFailure)
        assertEquals("{}", store.map[MyCollections.sharedKey])
    }

    @Test fun aSharedLoginsUntaggedTitlesAreTheHolders() {
        val share = LibraryShare("kid", "mum", listOf("mum", "kid"))
        assertTrue(!share.owns(listOf("tt1")) && share.owns("mum", listOf("tt1")))
        val writes = share.writes(listOf("tt1"), on = true, inCloud = true, t = 10)
        assertEquals(listOf(LibraryShare.Write("mum", true, 9), LibraryShare.Write("kid", true, 10)), writes)
    }

    @Test fun historyGroupsAndHideWatched() {
        val clock = BrowseClock(now = { 100L * 86_400_000 })
        val a = LibraryEntry(LibItem("tt1", "B", "movie"), date = 100L * 86_400_000 - 1000, point = null)
        val b = LibraryEntry(LibItem("tt2", "a", "series", state = LibState(timeOffset = 1, duration = 100)), date = null, point = null)
        assertEquals(listOf("Today", "No date"), LibraryView().groups(listOf(b, a), clock).map { it.title })
        assertEquals(listOf("tt1"), LibraryView(hideWatched = true, byDate = false).groups(listOf(a, b), clock).flatMap { g -> g.items.map { it.id } })
        assertEquals(listOf("tt2", "tt1"), LibraryView(sort = LibrarySort.title).groups(listOf(a, b), clock)[0].items.map { it.id })
    }

    @Test fun aChildIsRefusedWhatItsAgeMayNotSee() = runBlocking {
        val answers = mapOf(
            "find/tt1" to """{"movie_results":[{"id":1}]}""",
            "movie/1" to """{"release_date":"2000-01-01","genres":[{"id":35}],"release_dates":{"results":[{"iso_3166_1":"US","release_dates":[{"type":3,"certification":"R"}]}]}}""",
            "find/tt2" to """{"movie_results":[{"id":2}]}""",
            "movie/2" to """{"release_date":"2000-01-01","genres":[{"id":35}],"release_dates":{"results":[{"iso_3166_1":"US","release_dates":[{"type":3,"certification":"G"}]}]}}""",
        )
        val gate = KidsGate("k", Viewer.Kid(7), fetch = { url -> answers.entries.first { "/${it.key}?" in url }.value })
        assertEquals(listOf("tt2"), gate.allowed(listOf(Meta(id = "tt1", type = "movie"), Meta(id = "tt2", type = "movie"), Meta(id = "tt3", type = "movie"))).map { it.id })
        assertTrue(!KidsGate(null, Viewer.Kid(7)).allows("tt2", "movie"))
        assertTrue(KidsGate(null, Viewer.Everyone).allows("tt1", "movie"))
    }
}
