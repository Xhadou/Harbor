package app.harbor.phone.player

import app.harbor.tv.AddonSubtitle
import app.harbor.tv.AppModel
import app.harbor.tv.Fit
import app.harbor.tv.Meta
import app.harbor.tv.Screen
import app.harbor.tv.ShowTracks
import app.harbor.tv.SkipSegment
import app.harbor.tv.SkipTimes
import app.harbor.tv.SoundProfile
import app.harbor.tv.Stream
import app.harbor.tv.Video
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull

/** The app's own answers. Links that a debrid service makes are for whoever has those: this one plays addresses. */
open class AppFilmHost(protected val model: AppModel) : FilmHost {
    override val kid: Boolean get() = model.kid

    private fun number(k: String) = (model.setting(k) as? JsonPrimitive)?.doubleOrNull
    private fun words(k: String) = (model.setting(k) as? JsonPrimitive)?.contentOrNull
    private fun numbers(k: String) = (model.setting(k) as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.doubleOrNull }
    private fun color(k: String, least: Int) = words(k)?.trim(' ', '#')?.take(6)?.toLongOrNull(16)?.let { (0xFF000000 or it).toInt() } ?: least

    override fun settings(r: PlaybackRequest) = FilmSettings(
        seekBackMs = (number("seekBackStepSec") ?: 10.0).toLong().coerceIn(1, 600) * 1_000,
        seekForwardMs = (number("seekForwardStepSec") ?: 10.0).toLong().coerceIn(1, 600) * 1_000,
        autoPlayNext = model.autoPlayNext(),
        nextLeadSec = model.nextEpisodeLeadSec(),
        skips = model.skipSettings(),
        asksToResume = model.settingOn("resumePrompt", false),
        stillWatchingAfter = if (model.settingOn("stillWatching", false)) (number("stillWatchingAfter") ?: 3.0).toInt().coerceAtLeast(1) else 0,
        giveWayAfterSec = if (model.settingOn("autoNextStreamOnStall", true)) (number("autoNextStreamOnStallSec") ?: 10.0).toInt().coerceIn(5, 120) else null,
        endScreen = (number("endScreenLeadSec") ?: -1.0) != 0.0,
        endCountdownSec = (number("endScreenCountdownSec") ?: 15.0).toInt().coerceAtLeast(0),
        seekPictures = model.settingOn("seekPreviewEnabled", true),
        showsQuality = model.settingOn("showQualityInfo", false),
        moreSpeeds = numbers("customPlaybackSpeeds").filter { it in 0.1..4.0 }.map { it.toFloat() },
        moreSleepMinutes = numbers("customSleepMinutes").map { it.toInt() }.filter { it in 1..1440 },
        look = SubtitleLook(
            size = (number("subFontSize") ?: 32.0).toFloat().coerceIn(13f, 128f),
            color = color("subFontColor", 0xFFFFFFFF.toInt()).withAlpha(number("subOpacity") ?: 1.0),
            borderColor = color("subBorderColor", 0xFF000000.toInt()),
            border = (number("subBorderSize") ?: 0.0) > 0,
            style = words("subStyle") ?: "shadow",
            boxColor = color("subBoxColor", 0xFF000000.toInt()).withAlpha(number("subBoxOpacity") ?: 0.6),
            bold = model.settingOn("subBold", false),
            margin = (number("subMarginY") ?: 12.0).toFloat().coerceIn(0f, 80f),
        ),
        windowShowsSubtitles = model.settingOn("subShowInPip", true),
    )

    private fun Int.withAlpha(share: Double) = (this and 0xFFFFFF) or ((share.coerceIn(0.0, 1.0) * 255).toInt() shl 24)

    /** What the shared model knows a running film as. */
    protected fun screen(r: PlaybackRequest) = Screen.Play(
        (r.source.raw as? Stream)?.url ?: r.source.key, r.title.name, r.title.type, r.playId, r.title.name, r.title.poster, r.videoId, r.source.addon, r.source.bingeGroup, r.startMs,
    )

    /** A film as the pages ask for it, with the sources that were just listed behind the one chosen. */
    fun request(p: Screen.Play, auto: Boolean = false): PlaybackRequest {
        val listed = model.streams.orEmpty().takeIf { model.streamsFor == p.videoId }.orEmpty().filter { it.playable }
        val chosen = listed.firstOrNull { it.url == p.url } ?: Stream(p.title, "", p.url, null, p.addon.orEmpty(), p.bingeGroup)
        val title = model.metaFor(p.id) ?: Meta(p.id, p.type, p.name, poster = p.poster)
        return PlaybackRequest(title, p.id, p.videoId, source(chosen), (listed - chosen).map(::source), auto, p.startMs, id = "${p.videoId}|${p.url}|${p.startMs}")
    }

    override suspend fun open(s: FilmSource, r: PlaybackRequest, again: Boolean): OpenedFilm =
        (s.raw as? Stream)?.url?.let { OpenedFilm(it) } ?: throw OpenFailure()

    override fun placeOf(r: PlaybackRequest): Long = model.placeIn(screen(r))
    override fun started(r: PlaybackRequest) = model.rememberSource(screen(r))
    override fun save(r: PlaybackRequest, positionMs: Long, durationMs: Long) = model.saveProgress(screen(r), positionMs, durationMs)
    override fun scrobble(r: PlaybackRequest, action: String, percent: Double) = model.scrobble(screen(r), action, percent)
    override fun animeProgress(r: PlaybackRequest, ready: Boolean) = model.animeProgress(screen(r), ready)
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

    override fun skips(r: PlaybackRequest, durationMs: Long, url: String): Flow<List<SkipSegment>> = SkipTimes.fetch(r.playId, r.videoId, durationMs, model.introDbKey(), url)
    override suspend fun subtitles(r: PlaybackRequest): List<AddonSubtitle> = model.subtitlesFor(r.title.type, r.videoId)

    override fun sources(r: PlaybackRequest): Flow<List<FilmSource>> = flow { emit(streams(r.title, r.videoId)) }
    private suspend fun streams(m: Meta, videoId: String): List<FilmSource> = model.sourcesOf(m.type, videoId).filter { it.playable }.map(::source)

    override suspend fun find(v: Video, like: PlaybackRequest): PlaybackRequest? {
        val list = streams(like.title, v.id)
        val pick = sameRelease(list, like.source) ?: return null
        return like.copy(videoId = v.id, source = pick, others = list - pick, auto = true, startMs = null, saved = false)
    }

    override fun watched(r: PlaybackRequest): Set<String> = model.watchedEpisodes

    companion object {
        fun source(s: Stream) = FilmSource("${s.addon}|${s.url ?: s.infoHash}|${s.name}", s.name, s.detail, s.addon, s.bingeGroup, s.subtitles, s)
    }
}
