package app.harbor.core.titles

import app.harbor.core.library.KidsGate
import app.harbor.core.library.LocalStore
import app.harbor.core.library.Viewer
import app.harbor.core.library.WatchedWriter
import app.harbor.core.library.WatchingDesk
import app.harbor.tv.LibItem
import app.harbor.tv.Meta
import app.harbor.tv.TvProfile
import app.harbor.tv.Video
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.coroutines.EmptyCoroutineContext

/** A show's list in other orders, with hidden episodes and marks. */
@OptIn(ExperimentalCoroutinesApi::class)
class EpisodesModelTest {
    private val show = Meta(
        id = "tt1", type = "series", name = "Show",
        videos = (1..2).flatMap { s -> (1..2).map { Video(id = "tt1:$s:$it", season = s, episode = it, released = "2020-0$s-0${it}T00:00:00.000Z") } },
    )
    private var listed = show
    private val memory = object : LocalStore, TitleStore {
        val all = HashMap<String, String>()
        override fun string(key: String) = all[key]
        override fun set(value: String, key: String) { all[key] = value }
        override fun remove(key: String) { all -= key }
        override fun get(key: String): String? = null
    }

    /** TheTVDB: aired as the addon has them; on DVD all four are one season, the last first. */
    private val held = CompletableDeferred<Unit>()
    private var holdsDvd = false
    private var waiting = false
    private fun row(id: Int, s: Int, e: Int) = """{"id":$id,"seasonNumber":$s,"number":$e,"name":"Name $id","aired":"2020-01-01"}"""
    private val send: Send = { ask ->
        val path = ask.url.substringAfter("/v4")
        if (holdsDvd && "/episodes/dvd" in path) { waiting = true; held.await() }
        val data = when {
            path.startsWith("/search/remoteid") -> """[{"series":{"id":7}}]"""
            path.startsWith("/series/7/extended") -> """{"seasons":[{"id":1,"number":1,"type":{"type":"official","name":"Aired Order"}},{"id":2,"number":1,"type":{"type":"dvd","name":"DVD Order"}}]}"""
            "/episodes/dvd" in path -> """{"episodes":[${row(14, 1, 1)},${row(13, 1, 2)},${row(12, 1, 3)},${row(11, 1, 4)}]}"""
            "/episodes/default" in path -> """{"episodes":[${row(11, 1, 1)},${row(12, 1, 2)},${row(13, 2, 1)},${row(14, 2, 2)}]}"""
            else -> null
        }
        if (data == null) HttpReply(404, "") else HttpReply(200, """{"data":$data}""")
    }
    private val asks = Tvdb(null, "https://service.test", memory, send, pause = {}, work = EmptyCoroutineContext)

    private inner class Choices(var kind: TvdbOrder.Kind?) : EpisodeChoices() {
        val kept = HiddenEpisodes(memory, "p")
        override val tvdb get() = asks
        override val order get() = kind
        override val offersOrders get() = true
        override val hides get() = true
        override fun choose(order: TvdbOrder.Kind?) { kind = order }
        override fun hidden(show: String) = kept.of(show)
        override fun hide(show: String, v: Video, on: Boolean) = kept.set(show, v, on)
    }

    private val written = mutableListOf<List<Pair<Int, Int>>>()
    private var saves = true
    private val desk = WatchingDesk(object : WatchedWriter {
        override suspend fun episodes(m: Meta, episodes: List<Pair<Int, Int>>, on: Boolean): Boolean { written += episodes; return saves }
        override suspend fun film(m: Meta, on: Boolean) = saves
        override suspend fun forgetPlace(ids: List<String>, dropped: Boolean) = true
    })

    private suspend fun TestScope.title(seen: Set<String> = emptySet()): TitleModel {
        val source = object : TitleSource {
            override suspend fun meta(m: Meta) = listed
            override suspend fun place(m: Meta): LibItem? = null
            override suspend fun watched(m: Meta, place: LibItem?) = seen to false
        }
        val grown = Viewer.of(TvProfile("p", "P", null, "#888888", isPrimary = true))
        return TitleModel(backgroundScope, show, source, KidsGate(null, grown)).also { it.load() }
    }

    private fun EpisodesModel.ids() = items().map { it.video.id }

    @Test fun `another order keeps each episode's place, mark and source`() = runTest {
        val t = title(seen = setOf("2:2"))
        val list = EpisodesModel(backgroundScope, t, desk, choices = Choices(TvdbOrder.Kind.dvd)).also { it.open() }
        runCurrent()
        assertTrue(list.state.value.isReordered)
        assertEquals(listOf(TvdbOrder.Kind.aired, TvdbOrder.Kind.dvd), list.state.value.kinds)
        assertEquals(listOf("tt1:2:2", "tt1:2:1", "tt1:1:2", "tt1:1:1"), list.ids())
        assertEquals("the watched one is still that one", "tt1:2:2", list.items().first { it.video.key in t.state.value.watched }.video.id)
        list.mark(list.items()[1].video, true)
        runCurrent()
        assertEquals(listOf(listOf(2 to 1)), written)
        assertEquals(setOf("2:2", "2:1"), t.state.value.watched)

        list.choose(null)
        runCurrent()
        assertNull(list.state.value.order)
        assertEquals(setOf("2:2", "2:1"), t.state.value.watched)
    }

    @Test fun `an order that comes after another was chosen is dropped`() = runTest {
        holdsDvd = true
        val list = EpisodesModel(backgroundScope, title(), desk, choices = Choices(TvdbOrder.Kind.dvd)).also { it.open() }
        runCurrent()
        assertTrue(waiting)
        list.choose(null)
        runCurrent()
        held.complete(Unit)
        runCurrent()
        assertNull(list.state.value.order)
        assertEquals(listOf("tt1:1:1", "tt1:1:2"), list.ids())
    }

    @Test fun `a hidden episode is gone until it is asked for, and stays so`() = runTest {
        val t = title()
        val list = EpisodesModel(backgroundScope, t, desk, choices = Choices(null)).also { it.open() }
        runCurrent()
        list.hide(show.videos[0], true)
        assertEquals(listOf("tt1:1:2"), list.ids())
        list.showHidden(true)
        assertEquals(2, list.items().size)
        val again = EpisodesModel(backgroundScope, t, desk, choices = Choices(null)).also { it.open() }
        runCurrent()
        assertEquals(listOf("tt1:1:2"), again.ids())
        again.hide(show.videos[0], false)
        assertEquals(2, again.items().size)
        assertTrue(HiddenEpisodes(memory, "another").of("tt1").isEmpty())
    }

    @Test fun `a mark that couldn't be saved isn't shown`() = runTest {
        saves = false
        val t = title()
        val list = EpisodesModel(backgroundScope, t, desk)
        list.markSeason(true)
        runCurrent()
        assertTrue(list.state.value.unsaved)
        assertFalse(list.state.value.saving)
        assertTrue(t.state.value.watched.isEmpty())
        saves = true
        list.markAllReleased()
        runCurrent()
        assertEquals(4, t.state.value.watched.size)
        assertFalse(list.state.value.unsaved)
    }

    @Test fun `a search finds an episode once, though the addon lists it twice or gives no ids`() = runTest {
        listed = show.copy(videos = show.videos + show.videos[0] + listOf(1, 2).map { Video(id = "", season = 3, episode = it) })
        val list = EpisodesModel(backgroundScope, title(), desk, choices = Choices(null)).also { it.open() }
        runCurrent()
        list.search("s1e1")
        assertEquals(listOf("tt1:1:1"), list.ids())
        list.search("s")
        assertEquals(list.ids().distinct(), list.ids())
    }

    /** The show's second season as an anime addon lists it, and an episode it doesn't say the place of. */
    private val entry = Meta(
        id = "kitsu:7", imdb_id = "tt1", type = "series", name = "Entry",
        videos = (1..3).map { Video(id = "kitsu:7:$it", season = 1, episode = it, imdbSeason = if (it < 3) 2 else null, imdbEpisode = if (it < 3) it else null) },
    )

    @Test fun `an anime addon's entry has TheTVDB's seasons, and only those it is of`() = runTest {
        listed = entry
        val t = title()
        val list = EpisodesModel(backgroundScope, t, desk, choices = Choices(TvdbOrder.Kind.aired)).also { it.open() }
        runCurrent()
        assertEquals(listOf(2, TvdbOrder.REST), list.groups().map { (it.key as EpisodeGroup.Key.Ordered).number })
        assertEquals("Extras", list.groups()[1].name)
        assertEquals("an episode keeps its own id, by which sources are asked for", listOf("kitsu:7:1", "kitsu:7:2"), list.ids())
        assertEquals(listOf("Name 13", "Name 14"), list.items().map { it.video.label })

        list.mark(list.items()[1].video, true)
        runCurrent()
        assertEquals("and its own number, by which it is marked", listOf(listOf(1 to 2)), written)
        list.pick(EpisodeGroup.Key.Ordered(TvdbOrder.REST))
        assertEquals(listOf("kitsu:7:3"), list.ids())
        list.pick(EpisodeGroup.Key.Ordered(2))
        assertEquals("the addon's own season stays", 1, t.state.value.season)

        list.choose(TvdbOrder.Kind.dvd)
        runCurrent()
        assertEquals(listOf("kitsu:7:2", "kitsu:7:1"), list.ids())
    }

    @Test fun `an entry whose addon doesn't say where it aired keeps the addon's list`() = runTest {
        listed = entry.copy(videos = entry.videos.map { it.copy(imdbSeason = null, imdbEpisode = null) })
        val list = EpisodesModel(backgroundScope, title(), desk, choices = Choices(TvdbOrder.Kind.aired)).also { it.open() }
        runCurrent()
        assertNull(list.state.value.order)
        assertEquals(listOf("kitsu:7:1", "kitsu:7:2", "kitsu:7:3"), list.ids())
    }
}
