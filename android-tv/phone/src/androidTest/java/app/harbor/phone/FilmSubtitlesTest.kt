package app.harbor.phone

import android.net.Uri
import android.os.SystemClock
import androidx.annotation.OptIn
import androidx.media3.common.text.Cue
import androidx.media3.common.util.UnstableApi
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import app.harbor.core.subtitles.SubtitleLook
import app.harbor.core.subtitles.SubtitleSearching
import app.harbor.core.subtitles.SubtitleStore
import app.harbor.phone.pages.player.laid
import app.harbor.phone.player.FilmHost
import app.harbor.phone.player.FilmModel
import app.harbor.phone.player.FilmSettings
import app.harbor.phone.player.FilmSource
import app.harbor.phone.player.OpenedFilm
import app.harbor.phone.player.PlaybackRequest
import app.harbor.phone.player.SubtitleSources
import app.harbor.tv.Meta
import app.harbor.tv.TrackDefaults
import app.harbor.tv.Video
import java.io.File
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** A subtitle from a file of the viewer's own, over a film that rests on its first second. */
@RunWith(AndroidJUnit4::class)
@OptIn(UnstableApi::class)
class FilmSubtitlesTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private lateinit var film: FilmModel
    private val nowhere = Nowhere()

    private inner class Host(private val url: String) : FilmHost {
        var set = JsonObject(emptyMap())
        override var fills = false
        override val kid = true
        override fun trackDefaults() = TrackDefaults(listOf("xx"), listOf("xx"), false)
        override fun settings(r: PlaybackRequest) = FilmSettings(look = SubtitleLook.of(set), seekPictures = false)
        override fun change(settings: Map<String, JsonElement?>) { set = JsonObject((set + settings).mapNotNull { (k, v) -> v?.let { k to it } }.toMap()) }
        override suspend fun open(s: FilmSource, r: PlaybackRequest, again: Boolean) = OpenedFilm(url)
        override suspend fun find(v: Video, like: PlaybackRequest) = like.copy(videoId = v.id)
        // Nothing answers there, and nobody else is asked.
        override val subtitleSearch = SubtitleSources(
            SubtitleSearching({ JsonObject(emptyMap()) }, { null }, { emptyList() }, standIn = "http://127.0.0.1:9"),
            object : SubtitleStore { override fun string(key: String): String? = null; override fun set(value: String, key: String) {} },
        )
    }

    private fun <T> main(what: () -> T): T { var out: T? = null; instrumentation.runOnMainSync { out = what() }; @Suppress("UNCHECKED_CAST") return out as T }
    private fun until(what: String, done: () -> Boolean) {
        val end = SystemClock.elapsedRealtime() + 40_000
        while (!main(done)) { assertTrue("never: $what", SystemClock.elapsedRealtime() < end); SystemClock.sleep(50) }
    }
    private fun said() = film.cues.mapNotNull { it.text?.toString() }

    @After fun close() = main { film.close() }.also { SystemClock.sleep(600); nowhere.close() }

    @Test fun itsDelayAndLookCountAtOnceAndItEndsWithItsFilm() {
        val app = instrumentation.targetContext
        val file = File(app.cacheDir, "subtitles.mkv")
        instrumentation.context.assets.open("subtitles.mkv").use { from -> file.outputStream().use { from.copyTo(it) } }
        val videos = (1..2).map { Video("try:1:$it", "Part $it", season = 1, episode = it) }
        main {
            val source = FilmSource("one", "One")
            film = FilmModel(app, PlaybackRequest(Meta("try", "series", "A show", videos = videos), "try", "try:1:1", source, startMs = 0), Host(Uri.fromFile(file).toString()))
            film.player.exo.setVideoSurface(nowhere.surface)
            film.start(); film.rest()
        }
        until("the first picture") { film.cameUp }
        assertTrue("the film's own are listed", main { film.subtitles.tracks }.count { !it.external } == 3)
        main { film.desk!!.load("mine.srt", "1\n00:00:00,000 --> 00:00:00,600\nFirst line\n\n2\n00:00:00,600 --> 00:00:09,000\nSecond line\n".toByteArray()) }
        until("the file's line") { said() == listOf("First line") }
        main { film.subtitles.tracks.single { it.selected } }.let { assertTrue(it.external && it.title == "mine" && it.codec == "subrip") }

        main { film.subtitles.shift(-1.0) }
        until("the line that comes a second later") { said() == listOf("Second line") }
        assertEquals(-1.0, main { film.subtitles.delay }, 0.0)
        // Nothing has been said yet, once all is said later.
        main { film.subtitles.shift(2.0); assertEquals(emptyList<String>(), said()) }

        main {
            film.subtitles.change(mapOf("subAlignX" to JsonPrimitive("left"), "subFontSize" to JsonPrimitive(48)))
            assertEquals("left", film.subtitles.look.alignX)
            assertEquals(48.0, film.settings.look.size, 0.0)
            film.subtitles.change(mapOf("subAlignX" to null))
            assertEquals("center", film.subtitles.look.alignX)
        }

        main { film.playNext() }
        until("the next episode") { film.request.videoId == "try:1:2" && film.cameUp && film.picker?.tracks?.groups?.isNotEmpty() == true }
        SystemClock.sleep(1_000)
        assertFalse(main { film.subtitles.tracks }.any { it.external })
        assertEquals(emptyList<String>(), main { said() })
        assertEquals(0.0, main { film.subtitles.delay }, 0.0)
    }

    @Test fun styledLinesLoseTheirNotesWhereTheProfileWantsThat() {
        val app = instrumentation.targetContext
        val file = File(app.cacheDir, "notes.mkv")
        instrumentation.context.assets.open("notes.mkv").use { from -> file.outputStream().use { from.copyTo(it) } }
        main {
            val host = Host(Uri.fromFile(file).toString()).apply { set = JsonObject(mapOf("subHideSdh" to JsonPrimitive(true))) }
            film = FilmModel(app, PlaybackRequest(Meta("notes", "movie", "A film"), "notes", "notes", FilmSource("one", "One"), startMs = 0), host)
            film.player.exo.setVideoSurface(nowhere.surface)
            film.start(); film.rest()
        }
        until("the first picture") { film.cameUp }
        fun lines() = film.player.styled.handler.track?.getEvents()?.map { it.text }
        main { film.subtitles.choose(film.subtitles.tracks.single { it.lang == "en" }.number) }
        until("the line without its note") { lines()?.singleOrNull()?.let { "Who is there?" in it && "creaks" !in it } == true }
        // In other letters than Latin ones real words would go too.
        main { film.subtitles.choose(film.subtitles.tracks.single { it.lang == "ru" }.number) }
        until("the line as it is written") { lines() == listOf("[дверь] Кто там?") }
        main { film.desk!!.load("mine.ass", File(app.cacheDir, "mine.ass").apply { writeText(OWN) }.readBytes()) }
        until("the line of a file") { lines() == listOf("Yes", "Come in") }
    }

    /** As ProRes in a Matroska file, which Media3 leaves out of the tracks: its sound alone would play over a black screen. */
    @Test fun aFilmWhosePictureNobodyKnowsSaysSo() {
        val app = instrumentation.targetContext
        val file = File(app.cacheDir, "aac.mkv")
        instrumentation.context.assets.open("aac.mkv").use { from -> file.outputStream().use { from.copyTo(it) } }
        main { film = FilmModel(app, PlaybackRequest(Meta("odd", "movie", "A film"), "odd", "odd", FilmSource("one", "One"), startMs = 0), Host(Uri.fromFile(file).toString())); film.start() }
        until("the words") { film.failure != null }
        assertEquals("Can't play on this phone", main { film.failure!!.title })
        assertFalse(main { film.failure!!.retries })
    }

    @Test fun plainLinesStandWhereTheProfileWantsThem() {
        main { film = FilmModel(instrumentation.targetContext, PlaybackRequest(Meta("try", "movie", "A film"), "try", "try", FilmSource("one")), Host("")) }
        fun plain(s: String) = Cue.Builder().setText(s).build()
        val placed = Cue.Builder().setText("Up there").setLine(0f, Cue.LINE_TYPE_FRACTION).build()
        val left = listOf(plain("One"), placed, plain("Two")).laid(SubtitleLook(alignX = "left"), 0f)
        assertEquals(listOf("Up there", "One\nTwo"), left.map { it.text.toString() })
        assertEquals(Cue.ANCHOR_TYPE_START, left[1].positionAnchor)
        assertEquals(Cue.ANCHOR_TYPE_END, listOf(plain("One")).laid(SubtitleLook(alignX = "right"), 0f)[0].positionAnchor)
        assertEquals(Cue.DIMEN_UNSET, listOf(plain("One")).laid(SubtitleLook(), 4f)[0].position)
        assertEquals(listOf(placed), listOf(placed).laid(SubtitleLook(alignX = "left"), 4f))
    }

    private companion object {
        /** Two lines: a file with one is taken for no subtitle. */
        const val OWN = "[Script Info]\nScriptType: v4.00+\n\n[V4+ Styles]\nFormat: Name, Fontname, Fontsize\nStyle: Default,Arial,20\n\n[Events]\n" +
            "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\nDialogue: 0,0:00:00.00,0:00:05.00,Default,,0,0,0,,[sighs] Yes\n" +
            "Dialogue: 0,0:00:05.00,0:00:06.00,Default,,0,0,0,,Come in\n"
    }
}
