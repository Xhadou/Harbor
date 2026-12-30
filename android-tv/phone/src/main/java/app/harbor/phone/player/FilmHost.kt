package app.harbor.phone.player

import app.harbor.core.subtitles.SubtitleLook
import app.harbor.core.subtitles.SubtitlePrefs
import app.harbor.core.subtitles.SubtitleSearching
import app.harbor.core.subtitles.SubtitleStore
import app.harbor.core.subtitles.SyncFilm
import app.harbor.core.usage.Meter
import app.harbor.tv.AddonSubtitle
import app.harbor.tv.Meta
import app.harbor.tv.ShowTracks
import app.harbor.tv.SkipSegment
import app.harbor.tv.SkipSettings
import app.harbor.tv.SoundProfile
import app.harbor.tv.TrackDefaults
import app.harbor.tv.Video
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.serialization.json.JsonElement
import java.util.UUID

/** One source of a video as the player needs it. [key] tells two apart; [raw] is the list's own, for the host to open. */
data class FilmSource(
    val key: String,
    /** "4K · HDR · 5.1" and "Torrentio · 14 GB", as the panel lists it. */
    val title: String = "",
    val detail: String = "",
    val addon: String? = null,
    val bingeGroup: String? = null,
    val subtitles: List<AddonSubtitle> = emptyList(),
    val raw: Any? = null,
)

/** What is to be played. [playId] is the id its progress is kept under. */
data class PlaybackRequest(
    val title: Meta,
    val playId: String,
    val videoId: String,
    val source: FilmSource,
    /** The next best ones, for one that doesn't come up. */
    val others: List<FilmSource> = emptyList(),
    /** Started by itself: a source that takes long may give way too. */
    val auto: Boolean = false,
    /** Where to begin; null: where the host says it was left. */
    val startMs: Long? = null,
    /** A saved file: there is no other source. */
    val saved: Boolean = false,
    val id: String = UUID.randomUUID().toString(),
    /** Started in place of the source the show is watched from, whose addon hadn't answered yet. */
    val standsIn: Boolean = false,
) {
    val isMovie: Boolean get() = title.type == "movie"
    val episode: Video? get() = if (isMovie) null else title.videos.firstOrNull { it.id == videoId }
    /** In order, without the specials. */
    val episodes: List<Video> get() = if (isMovie) emptyList() else title.videos.filter { it.season > 0 }.sortedWith(compareBy({ it.season }, { it.episode }))
    val next: Video? get() = episodes.let { all -> all.indexOfFirst { it.id == videoId }.takeIf { it >= 0 }?.let { all.getOrNull(it + 1) } }
    val hasOthers: Boolean get() = !saved
    val anime: Boolean get() = title.id.startsWith("kitsu:") || title.id.startsWith("mal:") || title.genres.any { it.equals("anime", true) }
}

/** A link that can be played, with what its server wants to be told. */
data class OpenedFilm(val url: String, val headers: Map<String, String> = emptyMap())

/** Why there is no link. [words] are already the person's; [wantsService]: only a debrid service could fetch it. */
class OpenFailure(val words: String? = null, val wantsService: Boolean = false) : Exception(words)

/** How the profile has its player (Settings › Player), read as each film begins. */
data class FilmSettings(
    val seekBackMs: Long = 10_000,
    val seekForwardMs: Long = 10_000,
    val autoPlayNext: Boolean = true,
    /** -1: by the length; 0: no Up Next card. */
    val nextLeadSec: Int = -1,
    val skips: SkipSettings = SkipSettings(),
    val asksToResume: Boolean = false,
    /** 0: never asked. */
    val stillWatchingAfter: Int = 0,
    /** Seconds without a picture after which a source gives way; null: it doesn't. */
    val giveWayAfterSec: Int? = null,
    /** 0: "More like this" never comes. */
    val endScreen: Boolean = true,
    val endCountdownSec: Int = 15,
    val seekPictures: Boolean = true,
    val showsQuality: Boolean = false,
    /** The film's own lettering over the timeline. */
    val showsLogo: Boolean = true,
    val moreSpeeds: List<Float> = emptyList(),
    val moreSleepMinutes: List<Int> = emptyList(),
    val look: SubtitleLook = SubtitleLook(),
    val windowShowsSubtitles: Boolean = true,
    /** Words that keep a track from being picked by itself. */
    val blockedWords: List<String> = emptyList(),
    /** With the sound in one of the subtitle languages: a forced track, or none. */
    val forcedWithNativeAudio: Boolean = false,
    /** Where the second language stands, and its size against the main line. */
    val secondOnTop: Boolean = true,
    val secondScale: Float = 0.85f,
    /** Surround sound is mixed down to two channels. */
    val downmix: Boolean = false,
    /** How subtitles are picked by themselves; whether they start off is the show's own. */
    val subtitles: SubtitlePrefs = SubtitlePrefs(),
) {
    val speeds: List<Float> get() = (listOf(0.5f, 0.75f, 1f, 1.25f, 1.5f, 1.75f, 2f) + moreSpeeds).distinct().sorted()
    val sleepMinutes: List<Int> get() = (listOf(15, 30, 45, 60, 120, 180, 240, 360) + moreSleepMinutes).distinct().sorted()
}

/** Where subtitles are looked for as the profile set it up, and where its choices are kept. */
class SubtitleSources(val sources: SubtitleSearching, val kept: SubtitleStore)

/**
 * What the player asks of the app around it: the account, the addons, and the way to other pages.
 * Everything here is called on the main thread, and nothing may hold it up.
 */
interface FilmHost {
    val kid: Boolean get() = false
    fun settings(r: PlaybackRequest): FilmSettings = FilmSettings()

    // ---- What it costs
    /** Whose watching of what a film's bytes are counted for; null: for none in particular. */
    fun use(r: PlaybackRequest): Meter.Use? = null
    /** What is asked for now comes over the mobile network. */
    val onMobile: Boolean get() = false
    /** The month's limit for it is reached, and the viewer wants to be asked. */
    val asksOnMobile: Boolean get() = false

    // ---- The film
    /** The link to a source, a debrid service asked where it takes one. [again]: the last link broke, a fresh one. */
    suspend fun open(s: FilmSource, r: PlaybackRequest, again: Boolean): OpenedFilm
    fun placeOf(r: PlaybackRequest): Long = 0
    /** That place, where only a share of the film is known ([app.harbor.tv.GuessedStart]). */
    fun guessedPlace(r: PlaybackRequest): app.harbor.tv.GuessedPlace? = null
    /** [at] as it may be told; null where it is only a guess. */
    fun toldPlace(r: PlaybackRequest, at: Long): Long? = at.takeIf { guessedPlace(r)?.atMs != at }
    /** Harbor picked the source itself and passes it over for a while; [clip]: a clip stood in the film's place. */
    fun passedOver(r: PlaybackRequest, why: String, clip: Boolean = false) {}
    /** It can't be played: the lists of sources say so. */
    fun broke(r: PlaybackRequest) {}
    /** Its first picture is there. */
    fun started(r: PlaybackRequest) {}
    fun save(r: PlaybackRequest, positionMs: Long, durationMs: Long) {}
    /** A second of the film on screen. True: a child's day is over, and the film closes. */
    fun watchedASecond(): Boolean = false
    /** PublicMetaDB's place, told as the film goes; null where it isn't to be told. */
    fun places(r: PlaybackRequest): app.harbor.tv.PlaceKeeper? = null
    /** Trakt and Simkl: "start", "pause" or "stop", and how far it is in percent. */
    fun scrobble(r: PlaybackRequest, action: String, percent: Double) {}
    /** MyAnimeList and AniList; [ready]: far enough to count. */
    fun animeProgress(r: PlaybackRequest, ready: Boolean) {}
    /** The share of the title that counts as watched, where the person chose one. */
    fun watchedPoint(r: PlaybackRequest): Double? = null

    // ---- Tracks and speed, kept for the show
    fun trackDefaults(): TrackDefaults = TrackDefaults.fallback()
    fun showTracks(r: PlaybackRequest): ShowTracks? = null
    fun rememberTracks(r: PlaybackRequest, change: (ShowTracks) -> ShowTracks) {}
    fun speedFor(r: PlaybackRequest): Float = 1f
    fun setSpeedFor(r: PlaybackRequest, speed: Float) {}
    /** The picture fills the screen; this phone's own, as it is much wider than a film. */
    var fills: Boolean
    fun soundProfile(): SoundProfile = SoundProfile.Flat
    fun evenLoudness(): Boolean = false

    // ---- What goes with it
    fun skips(r: PlaybackRequest, durationMs: Long, url: String): Flow<List<SkipSegment>> = emptyFlow()
    /** Null where [subtitleSearch] looks for them. */
    suspend fun subtitles(r: PlaybackRequest): List<AddonSubtitle> = emptyList()
    val subtitleSearch: SubtitleSources? get() = null
    /** The film as subtitles are looked for: by its ids and numbers, and by its file. */
    fun subtitleFilm(r: PlaybackRequest) =
        SyncFilm(r.source.key, r.title, r.videoId, r.episode?.season, r.episode?.episode, addon = r.source.addon, release = r.source.title.ifBlank { null })
    /** Settings changed from the player, there at once in [settings]; null: the default again. */
    fun change(settings: Map<String, JsonElement?>) {}
    /** Another episode, ready to play from the release that plays now where there is one ([sameRelease]). */
    suspend fun find(v: Video, like: PlaybackRequest): PlaybackRequest? = null
    /** All sources of the video that plays, best first, while they come in. */
    fun sources(r: PlaybackRequest): Flow<List<FilmSource>> = emptyFlow()
    /** The episodes seen, as [Video.key]. */
    fun watched(r: PlaybackRequest): Set<String> = emptySet()
    suspend fun moreLike(r: PlaybackRequest): List<Meta> = emptyList()

    // ---- The way to other pages
    fun openTitle(m: Meta) {}
    /** The page with the list of sources, in the film's place. */
    fun chooseSource(r: PlaybackRequest) {}
    fun openDebridSettings() {}
}
