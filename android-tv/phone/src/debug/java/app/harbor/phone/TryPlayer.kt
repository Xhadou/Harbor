package app.harbor.phone

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.SystemClock
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import app.harbor.core.subtitles.SubtitleLook
import app.harbor.core.subtitles.SubtitlePrefs
import app.harbor.core.subtitles.SubtitleSearching
import app.harbor.core.subtitles.SubtitleStore
import app.harbor.core.usage.Meter
import app.harbor.phone.base.Standins
import app.harbor.phone.look.Text
import app.harbor.phone.pages.player.PlayerPage
import app.harbor.phone.player.FilmHost
import app.harbor.phone.player.FilmKeeper
import app.harbor.phone.player.FilmSettings
import app.harbor.phone.player.FilmSource
import app.harbor.phone.player.OpenedFilm
import app.harbor.phone.player.PlaybackRequest
import app.harbor.phone.player.SubtitleSources
import app.harbor.phone.player.sameRelease
import app.harbor.phone.usage.Networks
import app.harbor.tv.Addon
import app.harbor.tv.Meta
import app.harbor.tv.SkipKind
import app.harbor.tv.SkipSegment
import app.harbor.tv.Video
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/**
 * The player by itself, in debug builds only. Extras: url; show (true: three episodes of it); broken
 * (so many sources before it that fail); slow (seconds a link takes); at (seconds it was left at); ask
 * (the resume question); name; background; skip (an intro from 5 to 15 s); subs (the address of a
 * stand-in for every place subtitles come from); second (the language of the other line); measure (true:
 * how the film runs and how long the timeline's pictures take, into the log); count (true: see Standins).
 */
class TryPlayer : ComponentActivity() {
    private var request by mutableStateOf<PlaybackRequest?>(null)
    private lateinit var host: TryHost

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        if (savedInstanceState == null) take(intent) else host = TryHost(intent)
        if (intent.getStringExtra("measure") == "true") lifecycleScope.launch { measure() }
        setContent {
            Box(Modifier.fillMaxSize().background(Color(0xFF202020)), Alignment.Center) {
                Text("Closed. Tap to play again.", Modifier.clickable { take(intent) }.padding(40.dp), color = Color.White)
                request?.let { r -> PlayerPage(r, host) { if (request?.id == r.id) request = null } }
            }
        }
    }

    /** From the finger's first touch, and from each place it rests at, to the picture of that very place. */
    private suspend fun measure() {
        var line: Long? = null; var place = -1L; var down = 0L; var rests = 0L; var said = true; var second = 0L
        while (true) {
            delay(8)
            val film = FilmKeeper.film ?: continue
            val now = SystemClock.elapsedRealtime(); val at = film.scrubbing
            if (at != null && line == null) { down = now; Log.i("Measure", "finger down") }
            if (at == null && line != null) Log.i("Measure", "finger up")
            if (at != null && at != place) { rests = now; said = false }
            if (at != null && !said && film.pictures.has(at)) { said = true; Log.i("Measure", "the picture of ${at / 1000} s: ${now - rests} ms after coming to rest there, ${now - down} ms after the finger came down") }
            line = at; if (at != null) place = at
            if (now - second >= 1_000) {
                second = now
                val c = film.exo.videoDecoderCounters
                Log.i("Measure", "film at ${film.position / 1000} s, ${(film.buffered - film.position) / 1000} s ahead, ${if (film.buffering) "WAITS" else "runs"}, dropped ${c?.droppedBufferCount} of ${c?.renderedOutputBufferCount}, ${film.exo.videoFormat?.width}x${film.exo.videoFormat?.height}")
            }
        }
    }

    override fun onNewIntent(intent: Intent) { super.onNewIntent(intent); setIntent(intent); take(intent) }

    private fun take(i: Intent) {
        host = TryHost(i)
        val url = i.getStringExtra("url") ?: return
        // It stands for the internet, and counts as it does.
        Uri.parse(url).host?.let { Meter.shared.near = setOf(it) }
        if (i.getStringExtra("count") == "true") Standins.compare(application)
        val show = i.getStringExtra("show") == "true"
        val name = i.getStringExtra("name") ?: "A film to try"
        val videos = if (show) (1..2).flatMap { s -> (1..6).map { Video("try:$s:$it", if (it == 2) "An episode with a name that goes on for much longer than there is room" else "Part $it", season = s, episode = it) } } else emptyList()
        val title = Meta("try", if (show) "series" else "movie", name, background = i.getStringExtra("background"), releaseInfo = "2024", videos = videos)
        val good = FilmSource("good", "1080p · 5.1", "Example addon · 2.1 GB", "Example addon", "group", raw = url)
        val broken = (1..(i.getStringExtra("broken")?.toInt() ?: 0)).map { FilmSource("broken$it", "4K · HDR", "Broken $it", "Other addon", raw = "http://127.0.0.1:9/$it.mkv") }
        val all = broken + good
        request = PlaybackRequest(title, "try", if (show) "try:1:1" else "try", all.first(), all.drop(1), auto = true)
    }
}

private class TryHost(private val i: Intent) : FilmHost {
    private var place = (i.getStringExtra("at")?.toLong() ?: 0) * 1_000
    override var fills = false
    private var look = JsonObject(emptyMap())
    override fun change(settings: Map<String, JsonElement?>) { look = JsonObject((look + settings).mapNotNull { (k, v) -> v?.let { k to it } }.toMap()) }
    override val subtitleSearch = i.getStringExtra("subs")?.let { at ->
        val kept = HashMap<String, String>()
        SubtitleSources(
            SubtitleSearching({ JsonObject(emptyMap()) }, { null }, { listOf(Addon(at, "Stand-in", listOf(Addon.Resource("subtitles", null, null)))) }, standIn = at),
            object : SubtitleStore {
                override fun string(key: String) = kept[key]
                override fun set(value: String, key: String) { kept[key] = value }
            },
        )
    }
    override fun settings(r: PlaybackRequest) = FilmSettings(look = SubtitleLook.of(look), subtitles = SubtitlePrefs(secondLanguage = i.getStringExtra("second")), asksToResume = i.getStringExtra("ask") == "true", showsQuality = true, stillWatchingAfter = i.getStringExtra("still")?.toInt() ?: 0)

    override suspend fun open(s: FilmSource, r: PlaybackRequest, again: Boolean): OpenedFilm {
        delay((i.getStringExtra("slow")?.toLong() ?: 0) * 1_000)
        return OpenedFilm(s.raw as String)
    }
    override fun use(r: PlaybackRequest) = Meter.Use(r.title.id, r.title.name, null, "try", "1080p")
    override val onMobile get() = Networks.mobile.value
    override fun placeOf(r: PlaybackRequest) = place
    override fun save(r: PlaybackRequest, positionMs: Long, durationMs: Long) { place = positionMs; Log.i("TryPlayer", "saved ${r.videoId} at $positionMs of $durationMs") }
    override fun scrobble(r: PlaybackRequest, action: String, percent: Double) { Log.i("TryPlayer", "scrobble $action %.1f".format(percent)) }
    override fun skips(r: PlaybackRequest, durationMs: Long, url: String): Flow<List<SkipSegment>> = flowOf(if (i.getStringExtra("skip") == "true") listOf(SkipSegment(SkipKind.Intro, 5_000, 15_000)) else emptyList())
    override fun sources(r: PlaybackRequest) = flow { delay(700); emit(listOf(r.source) + r.others) }
    override suspend fun find(v: Video, like: PlaybackRequest): PlaybackRequest? { delay(500); place = 0; return sameRelease(listOf(like.source), like.source)?.let { like.copy(videoId = v.id, source = it) } }
    override fun watched(r: PlaybackRequest) = setOf("1:1")
    override suspend fun moreLike(r: PlaybackRequest) = (1..6).map { Meta("m$it", "movie", "Something like it $it") }
}
