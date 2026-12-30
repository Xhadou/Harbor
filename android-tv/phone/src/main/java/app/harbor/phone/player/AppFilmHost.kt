package app.harbor.phone.player

import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.Resolution
import app.harbor.core.subtitles.SubtitleLook
import app.harbor.core.subtitles.SubtitlePrefs
import app.harbor.core.subtitles.SyncFilm
import app.harbor.core.usage.Meter
import app.harbor.phone.base.Telling
import app.harbor.phone.base.Way
import app.harbor.phone.usage.UsageDesk
import app.harbor.tv.AddonSubtitle
import app.harbor.tv.AppModel
import app.harbor.tv.Fit
import app.harbor.tv.Meta
import app.harbor.tv.Screen
import app.harbor.tv.ShowTracks
import app.harbor.tv.SkipPlace
import app.harbor.tv.SkipSegment
import app.harbor.tv.SkipTimes
import app.harbor.tv.SoundProfile
import app.harbor.tv.Stream
import app.harbor.tv.Video
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull

/** The app's own answers. Links that a debrid service makes are for whoever has those: this one plays addresses. */
open class AppFilmHost(protected val model: AppModel, private val way: Way? = null, override val subtitleSearch: SubtitleSources? = null) : FilmHost {
    override val kid: Boolean get() = model.kid

    /** Trackers, with what a refused sign-in keeps from them waiting; null: told straight. */
    var telling: Telling? = null
    /** The book of what is fetched, and the viewer's limit. */
    var usage: UsageDesk? = null

    override fun use(r: PlaybackRequest): Meter.Use? =
        Meter.Use(r.title.id, r.title.name, r.title.poster, model.active?.syncId, (r.source.raw as? ParsedStream)?.resolution?.takeIf { it != Resolution.sd }?.text)
    override val onMobile: Boolean get() = usage?.onMobile == true
    override val asksOnMobile: Boolean get() = usage?.asks == true

    /** As the profile has it, else as every Harbor app begins. */
    private fun told(k: String) = model.setting(k) ?: model.phoneSettings.raw(k)
    private fun number(k: String) = (model.setting(k) as? JsonPrimitive)?.doubleOrNull
    private fun numbers(k: String) = (model.setting(k) as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.doubleOrNull }

    override fun settings(r: PlaybackRequest) = FilmSettings(
        seekBackMs = (number("seekBackStepSec") ?: 10.0).toLong().coerceIn(1, 600) * 1_000,
        seekForwardMs = (number("seekForwardStepSec") ?: 10.0).toLong().coerceIn(1, 600) * 1_000,
        autoPlayNext = model.autoPlayNext(),
        nextLeadSec = model.nextEpisodeLeadSec(),
        skips = model.skipSettings(),
        asksToResume = model.settingOn("resumePrompt", false),
        stillWatchingAfter = if (model.settingOn("stillWatching", false)) (number("stillWatchingAfter") ?: 3.0).toInt().coerceAtLeast(1) else 0,
        giveWayAfterSec = if (model.settingOn("autoNextStreamOnStall", false)) (number("autoNextStreamOnStallSec") ?: 10.0).toInt().coerceIn(5, 120) else null,
        endScreen = (number("endScreenLeadSec") ?: -1.0) != 0.0,
        endCountdownSec = (number("endScreenCountdownSec") ?: 15.0).toInt().coerceAtLeast(0),
        seekPictures = model.settingOn("seekPreviewEnabled", true),
        showsQuality = model.phoneSettings.showQualityInfo.value,
        showsLogo = model.phoneSettings.playerTitleLogo.value,
        moreSpeeds = numbers("customPlaybackSpeeds").filter { it in 0.1..4.0 }.map { it.toFloat() },
        moreSleepMinutes = numbers("customSleepMinutes").map { it.toInt() }.filter { it in 1..1440 },
        look = SubtitleLook.of(JsonObject(LOOK.mapNotNull { k -> model.setting(k)?.let { k to it } }.toMap())),
        windowShowsSubtitles = model.settingOn("subShowInPip", true),
        blockedWords = (told("trackBlockWords") as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.contentOrNull?.trim()?.lowercase()?.takeIf(String::isNotEmpty) },
        forcedWithNativeAudio = model.settingOn("forcedSubsWhenNativeAudio", false),
        secondOnTop = (told("subSecondaryPlacement") as? JsonPrimitive)?.contentOrNull != "bottom",
        secondScale = ((told("subSecondaryScale") as? JsonPrimitive)?.doubleOrNull ?: 0.85).toFloat().coerceIn(0.4f, 1.4f),
        downmix = model.settingOn("mpvDownmixStereo", false),
        subtitles = SubtitlePrefs(
            betterLater = model.settingOn("subtitleAutoUpgrade", false), embeddedFirst = model.settingOn("preferEmbeddedSubs", false),
            secondLanguage = (model.setting("secondarySubLang") as? JsonPrimitive)?.contentOrNull,
        ),
    )

    protected fun screen(r: PlaybackRequest) = r.screen

    /** A film the model began by itself, with the sources that were just listed behind the one chosen. */
    fun request(p: Screen.Play, auto: Boolean = false): PlaybackRequest {
        val listed = model.streams.orEmpty().takeIf { model.streamsFor == p.videoId }.orEmpty().filter { it.playable }
        val chosen = listed.firstOrNull { it.url == p.url } ?: Stream(p.title, "", p.url, null, p.addon.orEmpty(), p.bingeGroup)
        val title = model.metaFor(p.id) ?: Meta(p.id, p.type, p.name, poster = p.poster)
        return PlaybackRequest(title, p.id, p.videoId, source(chosen), (listed - chosen).map(::source), auto, p.startMs, id = "${p.videoId}|${p.url}|${p.startMs}")
    }

    override suspend fun open(s: FilmSource, r: PlaybackRequest, again: Boolean): OpenedFilm =
        (s.raw as? Stream)?.url?.let { OpenedFilm(it) } ?: throw OpenFailure()

    override fun placeOf(r: PlaybackRequest): Long = model.placeIn(screen(r), r.title)
    override fun guessedPlace(r: PlaybackRequest) = model.guessedPlace(screen(r), r.title)
    override fun started(r: PlaybackRequest) = model.rememberSource(screen(r))
    override fun save(r: PlaybackRequest, positionMs: Long, durationMs: Long) = model.saveProgress(screen(r), positionMs, durationMs)
    override fun scrobble(r: PlaybackRequest, action: String, percent: Double) {
        val told = telling?.playback(r.title, r.videoId) ?: return model.scrobble(screen(r), action, percent)
        told.scrobble(action, percent)
    }
    override fun places(r: PlaybackRequest) = model.placeKeeper(screen(r))
    override fun watchedASecond(): Boolean {
        model.watchedASecond()
        return model.timeUp().also { if (it) way?.film = null }
    }
    override fun animeProgress(r: PlaybackRequest, ready: Boolean) {
        val told = telling?.playback(r.title, r.videoId) ?: return model.animeProgress(screen(r), ready)
        told.anime(ready)
    }
    override fun watchedPoint(r: PlaybackRequest): Double? = model.watchedPoint(r.playId)

    override fun trackDefaults() = model.trackDefaults()
    override fun showTracks(r: PlaybackRequest): ShowTracks? = model.showTracks(r.playId)
    override fun rememberTracks(r: PlaybackRequest, change: (ShowTracks) -> ShowTracks) = model.rememberTracks(r.playId, change)
    override fun speedFor(r: PlaybackRequest): Float = model.speedFor(r.playId)
    override fun setSpeedFor(r: PlaybackRequest, speed: Float) = model.setSpeedFor(r.playId, speed)
    override var fills: Boolean
        get() = model.fit() == Fit.Fill
        set(on) = model.setFit(if (on) Fit.Fill else Fit.Fit)
    override fun soundProfile(): SoundProfile = model.soundProfile()
    override fun evenLoudness(): Boolean = model.evenLoudness()

    override fun skips(r: PlaybackRequest, durationMs: Long, url: String): Flow<List<SkipSegment>> =
        SkipTimes.fetch(r.playId, r.videoId, durationMs, model.introDbKey(), url, place = SkipPlace.of(r.title, r.playId, r.videoId))
    override suspend fun subtitles(r: PlaybackRequest): List<AddonSubtitle> = model.subtitlesFor(r.title.type, r.videoId)
    override fun change(settings: Map<String, JsonElement?>) = model.phoneSettings.change(settings)

    override fun subtitleFilm(r: PlaybackRequest): SyncFilm {
        val f = super.subtitleFilm(r)
        return when (val s = r.source.raw) {
            is Stream -> f.copy(infoHash = s.infoHash, release = s.name.ifBlank { null } ?: f.release)
            is ParsedStream -> s.stream.behaviorHints.let { h ->
                f.copy(
                    infoHash = s.stream.infoHash, file = s.stream.fileIdx?.toInt(), size = h?.videoSize?.toLong(), hash = h?.videoHash,
                    release = listOf(h?.filename, h?.fileName, s.stream.title, s.stream.description).firstOrNull { !it.isNullOrBlank() } ?: f.release,
                )
            }
            else -> f
        }
    }

    override fun sources(r: PlaybackRequest): Flow<List<FilmSource>> = flow { emit(streams(r.title, r.videoId)) }
    private suspend fun streams(m: Meta, videoId: String): List<FilmSource> = model.sourcesOf(m.type, videoId).filter { it.playable }.map(::source)

    override suspend fun find(v: Video, like: PlaybackRequest): PlaybackRequest? {
        val list = streams(like.title, v.id)
        val pick = sameRelease(list, like.source) ?: return null
        return like.copy(videoId = v.id, source = pick, others = list - pick, auto = true, startMs = null, saved = false)
    }

    override fun watched(r: PlaybackRequest): Set<String> = model.watchedEpisodes
    override suspend fun moreLike(r: PlaybackRequest): List<Meta> = model.titlesLike(r.title)
    override fun openTitle(m: Meta) { way?.run { film = null; open(m, null) } }

    companion object {
        private val LOOK = listOf(
            "subFontSize", "subFontColor", "subBorderColor", "subBorderSize", "subMarginY", "subAlignX", "subStyle", "subBold", "subOpacity", "subBoxColor",
            "subBoxOpacity", "subLineSpacing", "subHideSdh", "subLiftAboveControls", "subFontFamily", "customFonts", "subAssOverride", "subAssNormalizeSize",
        )

        fun source(s: Stream) = FilmSource("${s.addon}|${s.url ?: s.infoHash}|${s.name}", s.name, s.detail, s.addon, s.bingeGroup, s.subtitles, s)
    }
}

/** What the shared model knows a running film as. */
val PlaybackRequest.screen: Screen.Play
    get() = Screen.Play(
        (source.raw as? Stream)?.url ?: (source.raw as? ParsedStream)?.stream?.url ?: source.key,
        title.name, title.type, playId, title.name, title.poster, videoId, source.addon, source.bingeGroup, startMs,
    )
