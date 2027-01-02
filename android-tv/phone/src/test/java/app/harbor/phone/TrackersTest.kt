package app.harbor.phone

import android.app.Application
import androidx.compose.runtime.snapshots.Snapshot
import androidx.lifecycle.viewModelScope
import app.harbor.core.picker.Addon
import app.harbor.core.picker.OkHttpHTTP
import app.harbor.core.titles.TitleState
import app.harbor.phone.pages.settings.trackerAge
import app.harbor.core.titles.HttpReply
import app.harbor.core.titles.TrackedIds
import app.harbor.phone.base.AppTrackers
import app.harbor.phone.base.LibraryTab
import app.harbor.phone.base.PhoneStore
import app.harbor.phone.base.Telling
import app.harbor.phone.base.Way
import app.harbor.phone.look.MenuItem
import app.harbor.phone.pages.title.AppTitleDesk
import app.harbor.phone.pages.title.TitleWeb
import app.harbor.phone.pages.title.part
import app.harbor.phone.player.AppFilmHost
import app.harbor.phone.player.FilmSource
import app.harbor.phone.player.PlaybackRequest
import app.harbor.phone.sources.SourceCenter
import app.harbor.phone.sources.SourceFilmHost
import app.harbor.phone.sources.SourceHost
import app.harbor.tv.AppHost
import app.harbor.tv.AppModel
import app.harbor.tv.LibItem
import app.harbor.tv.LibState
import app.harbor.tv.Meta
import app.harbor.tv.Net
import app.harbor.tv.ProfileSettingsStore
import app.harbor.tv.ReleaseChannel
import app.harbor.tv.SecretStore
import app.harbor.tv.SigninEntry
import app.harbor.tv.Tracker
import app.harbor.tv.TvProfile
import app.harbor.tv.Video
import java.nio.file.Files
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.job
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** The profile's trackers joined to its pages, against services that are only here. */
@OptIn(ExperimentalCoroutinesApi::class)
class TrackersTest {
    private class Host : AppHost {
        override val appName = "Loaf Test"
        override val deviceName = "Test"
        override val thisDevice = "this device"
        override val releases: ReleaseChannel? = null
        override val hasIntro = false
        override val storage = SecretStore { MemoryNotes() }
        override fun publishContinue(items: List<LibItem>) {}
    }

    private val asked = CopyOnWriteArrayList<String>()
    private val told = CopyOnWriteArrayList<String>()
    private val me = TvProfile("a", "A", null, "#888888", isPrimary = true)
    private lateinit var app: AppModel
    private lateinit var telling: Telling
    private val scopes = mutableListOf<CoroutineScope>()
    @Volatile private var refuses = false
    private fun scope() = CoroutineScope(SupervisorJob() + Dispatchers.Main).also { scopes += it }

    private fun answer(url: String): Pair<Int, String> = when {
        url == "https://stremboxd.test/x/manifest.json" -> 200 to """{"id":"community.stremboxd","name":"Stremboxd","version":"1","types":["movie"],"resources":["catalog"],"catalogs":[{"type":"movie","id":"letterboxd-popular","name":"Popular"},{"type":"movie","id":"letterboxd-watchlist","name":"Watchlist"}]}"""
        url == "https://other.test/manifest.json" -> 200 to """{"id":"other","name":"Other","version":"1","types":["movie"],"resources":["catalog"],"catalogs":[]}"""
        url == "https://stremboxd.test/x/catalog/movie/letterboxd-watchlist.json" -> 200 to """{"metas":[{"id":"tt1","type":"movie","name":"Heat"},{"id":"tt1","type":"movie","name":"Heat"}]}"""
        "api.ani.zip" in url && "imdb_id=tt7" in url -> 200 to """{"mappings":{"anilist_id":4,"mal_id":6,"type":"TV"},"episodes":{"1":{"seasonNumber":1,"episodeNumber":1}}}"""
        "api.ani.zip" in url && "anilist_id=5" in url -> 200 to """{"mappings":{"anilist_id":5,"mal_id":7,"type":"TV"},"episodes":{"1":{"seasonNumber":2,"episodeNumber":1},"2":{"seasonNumber":2,"episodeNumber":2}}}"""
        "api.ani.zip" in url && "imdb_id=tt8" in url -> 200 to """{"mappings":{"anilist_id":5,"mal_id":7,"type":"MOVIE"},"episodes":{"1":{"seasonNumber":0,"episodeNumber":3}}}"""
        "api.ani.zip" in url && "kitsu_id=42" in url -> 200 to """{"mappings":{"kitsu_id":42,"imdb_id":"tt77002","type":"TV"},"episodes":{"2":{"seasonNumber":2,"episodeNumber":2}}}"""
        "relations.yuna.moe" in url -> 200 to """{"kitsu":42,"anilist":5,"myanimelist":7}"""
        "graphql.anilist.co" in url -> if (refuses) 401 to """{"errors":[{"message":"Invalid token","status":401}]}""" else 200 to """{"data":{"Media":{"id":5,"episodes":12,"mediaListEntry":null,"relations":{"edges":[{"relationType":"SEQUEL","node":{"id":5,"format":"TV","seasonYear":2024}}]}}}}"""
        "/meta/series/kitsu:42" in url || "/meta/series/kitsu%3A42" in url -> 200 to """{"meta":{"id":"kitsu:42","type":"series","name":"Anime"}}"""
        else -> 404 to "{}"
    }

    @Before fun begin() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
        Net.client = OkHttpClient.Builder().addInterceptor { chain ->
            val url = chain.request().url.toString()
            asked += url
            chain.request().body?.let { b -> told += okio.Buffer().also(b::writeTo).readUtf8() }
            val (code, said) = answer(url)
            Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(code).message("").body(said.toResponseBody("application/json".toMediaType())).build()
        }.build()
        app = AppModel(Application(), Host())
        app.active = me
        telling = Telling(app, MemoryNotes(), life = scope())
    }

    @After fun end() {
        Net.client = OkHttpClient.Builder().addInterceptor { throw java.io.IOException("the test is over") }.build()
        runBlocking { withTimeout(10_000) { (scopes + app.viewModelScope).forEach { it.coroutineContext.job.cancelAndJoin() } } }
        Dispatchers.resetMain()
    }

    private fun until(what: () -> Boolean) = runBlocking {
        checkNotNull(withTimeoutOrNull(10_000) { while (!what()) { Snapshot.sendApplyNotifications(); delay(10) }; true }) { "asked $asked, told $told" }
    }

    private fun signIn(name: String, token: String = "t", at: Long = System.currentTimeMillis()) {
        app.trackers.merge("a", mapOf(Tracker.AniList.key to SigninEntry(at, """{"accessToken":"$token","createdAt":1,"expiresAt":${at + 90L * 86_400_000},"userId":3,"userName":"$name"}""")), emptyMap())
        // A sign-in from the vault is seen with the next change of one here.
        app.trackers.setSource("a", Tracker.AniList.key, "own")
    }

    private fun signInToTrakt() {
        // A sign-in made with another Trakt app is none.
        val ours = Class.forName("app.harbor.tv.TrackersKt").getDeclaredField("TRAKT_CLIENT_ID").apply { isAccessible = true }.get(null)
        app.trackers.merge("a", mapOf(Tracker.Trakt.key to SigninEntry(System.currentTimeMillis(), """{"app":"$ours","accessToken":"t","refreshToken":"r","createdAt":${System.currentTimeMillis() / 1_000},"expiresIn":7000000,"username":"ann"}""")), emptyMap())
        app.trackers.setSource("a", Tracker.Trakt.key, "own")
    }

    private fun trackers() = AppTrackers(app, me, scope(), telling, MemoryNotes())

    @Test fun `a title's menu ends with the trackers that are connected`() {
        val mine = trackers()
        val desk = AppTitleDesk(
            app, me, scope(), scope(), Way(), PhoneStore(Files.createTempDirectory("titles").toFile()), null, { emptyList() }, TitleWeb(Net::get) { r -> answer(r.url).let { (code, said) -> HttpReply(code, said) } },
        ).apply { opened = mine::follow; elsewhere = mine::items }
        val model = desk.title(scope(), Meta(id = "kitsu:42", type = "series", name = "Anime"), null)
        runBlocking { model.load() }
        assertTrue(desk.more(model.state.value).isEmpty())
        signIn("ann")
        until { desk.more(model.state.value).isNotEmpty() }
        assertEquals(listOf("Add to AniList"), desk.more(model.state.value).map { (it as MenuItem.Deed).words })
        app.trackers.disconnect("a", Tracker.AniList)
        until { desk.more(model.state.value).isEmpty() }
    }

    private val show = Meta(id = "kitsu:42", type = "series", name = "Anime", videos = (1..3).map { Video(id = "kitsu:42:$it", season = 1, episode = it, released = "2020-01-0${it}T00:00:00.000Z") })

    @Test fun `episodes ticked by hand move the anime list to the furthest`() {
        signIn("ann")
        val mine = trackers()
        mine.ticked(show, listOf(1 to 1), on = false)
        mine.ticked(show, listOf(1 to 1, 1 to 2), on = true)
        until { told.any { "SaveMediaListEntry" in it } }
        assertTrue(told.none { "\"progress\":1" in it })
        assertTrue(told.any { "\"progress\":2" in it && "\"mediaId\":5" in it })
    }

    @Test fun `a bookmark reaches the trackers that keep one, and no anime list`() {
        signIn("ann")
        signInToTrakt()
        trackers().saved(Meta(id = "tmdb:movie:5", type = "movie", name = "Film"), listOf("tt1", "tmdb:movie:5"), on = true)
        until { asked.any { "/sync/watchlist" in it } }
        assertTrue(told.any { "\"imdb\":\"tt1\"" in it })
        assertTrue(asked.none { "graphql.anilist.co" in it })
    }

    @Test fun `each tracker has its list, and another account another one`() {
        val mine = trackers()
        assertNull(mine.list(LibraryTab.Saved))
        assertNull(mine.list(LibraryTab.History))
        val none = mine.list(LibraryTab.AniList)!!
        assertTrue(!none.connected)
        signIn("ann")
        val anns = mine.list(LibraryTab.AniList)!!
        assertTrue(anns.connected)
        assertNotSame(none, anns)
        assertSame(anns, mine.list(LibraryTab.AniList))
        signIn("ben", "u", System.currentTimeMillis() + 5)
        assertNotSame(anns, mine.list(LibraryTab.AniList))
    }

    // ------------------------------------------------------------ Letterboxd, by an address from stremboxd.com

    private class Changing(words: String) : ProfileSettingsStore {
        var kept = Json.parseToJsonElement(words) as JsonObject
        override fun read(syncId: String): JsonObject = kept
        override suspend fun write(syncId: String, changes: Map<String, JsonElement?>): Boolean {
            kept = JsonObject(kept + changes.mapNotNull { (k, v) -> v?.let { k to it } })
            return true
        }
    }

    private val film = TrackedIds(imdb = "tt1", isMovie = true, isAnime = false)
    private val address = "https://stremboxd.test/x/manifest.json"

    private fun install(mine: AppTrackers, typed: String = address) = runBlocking { mine.settings.installStremboxd(typed) }

    @Test fun `only an address of stremboxd's is installed from Letterboxd's page`() {
        val mine = trackers()
        assertTrue(!mine.settings.letterboxdConnected())
        assertEquals("That address isn't from stremboxd.com.", install(mine, "https://other.test/manifest.json"))
        assertEquals("Couldn't read that addon URL.", install(mine, "https://nobody.test/manifest.json"))
        assertTrue(!mine.settings.letterboxdConnected())
        assertNull(install(mine))
        assertTrue(mine.settings.letterboxdConnected())
    }

    @Test fun `connected, it has reviews and a watchlist, and switched off on this phone neither`() {
        val mine = trackers()
        assertTrue(mine.talk(scope(), film).isEmpty())
        assertNull(install(mine))
        assertEquals(1, mine.talk(scope(), film).size)
        assertTrue(mine.letterboxd)
        val list = mine.list(LibraryTab.Letterboxd)!!
        assertTrue(list.connected)
        runBlocking { list.load() }
        assertEquals(listOf("tt1"), list.sections!!.single().rows.map { it.meta.id })
        app.addonDesk.turn(address, false)
        // Settings still say so.
        assertTrue(mine.settings.letterboxdConnected())
        assertTrue(!mine.letterboxd)
        assertTrue(mine.talk(scope(), film).isEmpty())
        assertTrue(!mine.list(LibraryTab.Letterboxd)!!.connected)
    }

    @Test fun `a child's Letterboxd is never connected`() {
        assertNull(install(trackers()))
        val child = AppTrackers(app, me.copy(kid = true), scope(), telling, MemoryNotes())
        assertTrue(!child.settings.letterboxdConnected())
        assertTrue(!child.letterboxd)
        assertTrue(child.talk(scope(), film).isEmpty())
    }

    @Test fun `removed on Letterboxd's page it isn't asked to be set up again`() {
        val store = Changing("""{"letterboxd":{"enabled":true,"username":"kay"}}""")
        app.profileSettings = store
        val mine = trackers()
        assertTrue(mine.settings.setUpAgain)
        assertNull(install(mine))
        assertTrue(!mine.settings.setUpAgain)
        assertTrue(runBlocking { mine.settings.removeStremboxd(mine.settings.stremboxd!!) })
        until { "false" in store.kept["letterboxd"].toString() }
        assertTrue(!mine.settings.letterboxdConnected())
        assertTrue(!mine.settings.setUpAgain)
        assertTrue("kay" in store.kept["letterboxd"].toString())
    }

    @Test fun `nothing is said of a film or an anime where neither was asked for`() {
        val mine = trackers()
        assertTrue(mine.talk(scope(), TrackedIds(imdb = "tt1", isMovie = true, isAnime = false)).isEmpty())
        assertTrue(mine.talk(scope(), TrackedIds(aniList = 5, isMovie = false, isAnime = true)).isEmpty())
    }

    @Test fun `an episode watched while the sign-in was refused goes out with the next one`() {
        signIn("ann")
        val mine = trackers()
        refuses = true
        telling.playback(Meta(id = "kitsu:42", type = "series", name = "Anime"), "kitsu:42:3")!!.anime(ready = true)
        until { telling.waiting.any("a") }
        assertNull(app.trackers.session("a", Tracker.AniList))
        assertTrue(!mine.list(LibraryTab.AniList)!!.connected)
        refuses = false
        asked.clear()
        signIn("ann", "u", System.currentTimeMillis() + 5)
        until { !telling.waiting.any("a") }
        assertTrue(asked.any { "graphql.anilist.co" in it })
    }

    @Test fun `how long ago a tracker was connected is said in days, then in months`() {
        val day = 86_400_000L
        assertEquals(
            listOf("today", "1 day ago", "29 days ago", "1 month ago", "3 months ago"),
            listOf(0L, 1L, 29L, 59L, 95L).map { trackerAge(0, it * day) },
        )
    }

    /** As the player tells it: through its host. */
    private fun plays(title: Meta, videoId: String) =
        AppFilmHost(app).apply { telling = this@TrackersTest.telling }.animeProgress(PlaybackRequest(title, title.id, videoId, FilmSource("s", "S")), ready = true)

    @Test fun `an episode played under IMDb's or TMDB's number moves the entry of its season`() {
        signIn("ann")
        plays(Meta(id = "tmdb:tv:70", type = "series", name = "Anime", imdb_id = "tt7"), "tmdb:tv:70:2:2")
        until { told.any { "SaveMediaListEntry" in it } }
        assertTrue(told.any { "\"progress\":2" in it && "\"mediaId\":5" in it })
    }

    /** An anime addon's episode, the third of its entry, which IMDb has as the show's 2x05. */
    private fun entry(imdb: String) =
        Meta(id = "kitsu:42", type = "series", name = "Anime", imdb_id = imdb, videos = listOf(Video(id = "kitsu:42:3", season = 1, episode = 3, imdbSeason = 2, imdbEpisode = 5)))

    @Test fun `Trakt hears of an anime's episode where it aired`() {
        signInToTrakt()
        val r = PlaybackRequest(entry("tt9"), "kitsu:42", "kitsu:42:3", FilmSource("s", "S"))
        AppFilmHost(app).apply { telling = this@TrackersTest.telling }.scrobble(r, "stop", 90.0)
        until { told.any { "\"progress\"" in it } }
        assertTrue(asked.any { "/scrobble/stop" in it })
        val said = told.single { "\"progress\"" in it }
        assertTrue(said, "\"imdb\":\"tt9\"" in said && "\"season\":2" in said && "\"number\":5" in said)
    }

    @Test fun `skip times are asked for where an anime's episode aired`() {
        val r = PlaybackRequest(entry("tt77001"), "kitsu:42", "kitsu:42:3", FilmSource("s", "S"))
        runBlocking { withTimeout(10_000) { AppFilmHost(app).skips(r, 1_440_000, "").toList() } }
        assertTrue("$asked", asked.any { "theintrodb.org" in it && "imdb_id=tt77001&season=2&episode=5" in it })
        assertTrue("$asked", asked.none { "tt77001" in it && "episode=3" in it })
    }

    private class Kept(private val words: String) : ProfileSettingsStore {
        override fun read(syncId: String): JsonObject = Json.parseToJsonElement(words) as JsonObject
        override suspend fun write(syncId: String, changes: Map<String, JsonElement?>): Boolean = true
    }

    /** As the phone plays it, with the sources' own host. */
    private fun skipTimes(videoId: String, episode: Int) {
        val m = Meta(id = "kitsu:42", type = "series", name = "Anime", videos = listOf(Video(id = videoId, season = 1, episode = episode)))
        val center = SourceCenter(object : SourceHost() {
            override val profile = "a"
            override val addons = emptyList<Addon>()
            override val settings: JsonObject? = null
        }, scope(), OkHttpHTTP(Net.client))
        runBlocking { withTimeout(10_000) { SourceFilmHost(app, center).skips(PlaybackRequest(m, m.id, videoId, FilmSource("s", "S")), 1_440_000, "").toList() } }
    }

    @Test fun `where an anime's episode aired is looked up for its skip times, if anybody wants them`() {
        app.profileSettings = Kept("""{"showSkipButton":false}""")
        skipTimes("kitsu:42:2", 2)
        assertTrue("$asked", asked.none { "api.ani.zip" in it })
        app.profileSettings = Kept("""{"showSkipButton":false,"autoSkipIntro":true}""")
        skipTimes("kitsu:42:2", 2)
        assertTrue("$asked", asked.any { "theintrodb.org" in it && "imdb_id=tt77002&season=2&episode=2" in it })
    }

    @Test fun `the bar under an entry's episode knows a place kept where it aired`() {
        val m = entry("tt9")
        val left = LibItem("tt9", "Anime", "series", state = LibState(timeOffset = 300, duration = 1_200, video_id = "tt9:2:5"))
        assertEquals(0.25, part(TitleState(m, place = left), m.videos[0])!!, 0.001)
        assertNull(part(TitleState(m, place = left.copy(state = left.state!!.copy(video_id = "tt9:1:3"))), m.videos[0]))
        assertNull(part(TitleState(m, place = left, watched = setOf(m.videos[0].key)), m.videos[0]))
        // Playback goes on from there as well.
        app.continueWatching = listOf(left)
        assertEquals(300, AppFilmHost(app).placeOf(PlaybackRequest(m, m.id, "kitsu:42:3", FilmSource("s", "S"))))
    }

    @Test fun `a film of the series played moves its own entry`() {
        signIn("ann")
        plays(Meta(id = "tt8", type = "movie", name = "Film"), "tt8")
        until { told.any { "SaveMediaListEntry" in it } }
        assertTrue(told.any { "\"progress\":1" in it && "\"mediaId\":5" in it })
    }

    @Test fun `without an anime list nobody is asked what was played`() {
        plays(Meta(id = "tt7", type = "series", name = "Anime"), "tt7:2:2")
        signIn("ann")
        plays(Meta(id = "tt7", type = "series", name = "Anime"), "tt7:1:9")
        until { asked.any { "imdb_id=tt7" in it } }
        runBlocking { delay(200) }
        assertEquals(1, asked.count { "imdb_id=tt7" in it })
        assertTrue(told.none { "SaveMediaListEntry" in it })
    }
}
