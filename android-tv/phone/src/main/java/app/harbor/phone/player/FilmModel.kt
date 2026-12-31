package app.harbor.phone.player

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.SystemClock
import android.util.Log
import androidx.annotation.OptIn
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Tracks
import androidx.media3.common.VideoSize
import androidx.media3.common.text.Cue
import androidx.media3.common.text.CueGroup
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.HttpDataSource
import androidx.media3.session.MediaSession
import app.harbor.core.base.tr
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.QualityMark
import app.harbor.core.subtitles.SubLang
import app.harbor.core.subtitles.SubtitleDesk
import app.harbor.core.subtitles.SubtitleFinder
import app.harbor.core.subtitles.SubtitleMemory
import app.harbor.core.usage.Meter
import app.harbor.core.usage.UsageBook
import app.harbor.phone.player.FilmAudience.Event
import app.harbor.phone.player.FilmAudience.Order
import app.harbor.tv.*
import java.io.File
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/** What the player asks over the picture before it goes on. */
sealed interface PlayerPrompt {
    /** Where the video was left, in milliseconds; null where only a share of it is known, and its time not yet. */
    data class Resume(val at: Long?) : PlayerPrompt
    data class StillWatching(val until: Long) : PlayerPrompt
    /** The month's limit for mobile data is reached. Nothing is fetched before the answer. */
    data object Mobile : PlayerPrompt
}

/** The one panel that is open. */
enum class Panel { Subtitles, Audio, Episodes, Sources, More, Speed, Sleep, Chapters }

/** Why the film can't be seen. */
data class SourceError(val title: String, val detail: String, val wantsService: Boolean = false, val silent: Boolean = false, val retries: Boolean = true) {
    companion object {
        /** [status]: the server's answer, 0 where there was none, null where it answered and the film still didn't open. */
        fun of(status: Int?, exhausted: Boolean, unplayable: Boolean = false) = when {
            exhausted -> SourceError(tr("Harbor couldn't start any source"), tr("Every source Harbor tried failed to start. Pick a different one, or try again in a moment."))
            unplayable -> SourceError(tr("Can't play on this phone"), tr("The file is in a format this phone can't play. Pick another source."), retries = false)
            status == 0 -> SourceError(tr("This source didn't respond"), tr("The provider's server could not be reached. It may be offline, or you have no connection."))
            status != null && status >= 500 -> SourceError(tr("This source is down"), tr("The provider's server returned an error. Nothing on Harbor's side can fix this. Pick another source."))
            status != null && status >= 400 -> SourceError(tr("This source rejected the stream"), tr("The provider refused the request. The link is likely expired, region locked, or out of quota."))
            else -> SourceError(tr("Harbor couldn't play this source"), tr("The source responded but the stream would not open. Try a different one."))
        }
    }
}

/**
 * One playback and the rules around it, looked at four times a second: the player underneath, skips,
 * Up Next, resume, tracks by the profile's languages, and saving the place. It is no page's: the
 * [FilmKeeper] holds it.
 */
@OptIn(UnstableApi::class)
class FilmModel(val context: Context, first: PlaybackRequest, val host: FilmHost) {
    var request by mutableStateOf(first)
        private set
    var settings by mutableStateOf(host.settings(first))
        private set
    val player = FilmPlayer(context, downmix = settings.downmix)
    internal val exo = player.exo
    private val scope = MainScope()
    private val audience = FilmAudience()
    private val ears = FilmEars(context, ::hear)
    private val effects = SoundEffects(player.session)
    val pictures = SeekPictures(context, scope)
    val subtitles = FilmSubtitles(this)
    /** Picks and fetches subtitles; null where the host has no search for them. */
    val desk: SubtitleDesk? = host.subtitleSearch?.let { s ->
        val folder = File(context.cacheDir, "subtitles")
        SubtitleDesk(SubtitleFinder(s.sources, scope, folder), subtitles, SubtitleMemory(s.kept), scope, folder)
    }
    /** The desk's or the profile's pick is no choice of the show's. */
    private var quiet = false
    var session: MediaSession? = null
        private set

    // ---- What the page shows

    var position by mutableLongStateOf(0L); private set
    var duration by mutableLongStateOf(0L); private set
    var buffered by mutableLongStateOf(0L); private set
    /** Asked to run, whether or not there is anything to show yet. */
    var wanted by mutableStateOf(true); private set
    var buffering by mutableStateOf(true); private set
    var ended by mutableStateOf(false); private set
    /** The file now loaded has shown a picture. */
    var cameUp by mutableStateOf(false); private set
    var size by mutableStateOf(VideoSize.UNKNOWN); private set
    var cues by mutableStateOf<List<Cue>>(emptyList()); private set
    var chapters by mutableStateOf<List<Chapter>>(emptyList()); private set
    var failure by mutableStateOf<SourceError?>(null); private set
    var pill by mutableStateOf<StreamPill?>(null); private set
    var gaveWay by mutableStateOf(0); private set
    var closed by mutableStateOf(false); private set
    var picker by mutableStateOf<TrackPicker?>(null); private set
    /** What the addons have for this film; null while they are asked. */
    var addonSubtitles by mutableStateOf<List<AddonSubtitle>?>(null); private set
    var subtitleShift by mutableLongStateOf(0L); private set
    var soundShift by mutableLongStateOf(0L); private set
    var speed by mutableFloatStateOf(1f); private set
    var held by mutableStateOf<Float?>(null); private set
    var fills by mutableStateOf(host.fills); private set
    var inWindow by mutableStateOf(false); private set

    var controlsShown by mutableStateOf(true)
    var panel by mutableStateOf<Panel?>(null); private set
    var prompt by mutableStateOf<PlayerPrompt?>(null); private set
    var toast by mutableStateOf<String?>(null); private set
    var activeSkip by mutableStateOf<SkipSegment?>(null); private set
    var undo by mutableStateOf<SkipUndo?>(null); private set
    /** What is left before the next episode begins; -1 where it only stands there. */
    var upNextLeft by mutableStateOf<Long?>(null); private set
    /** The episode being looked for. */
    var starting by mutableStateOf<String?>(null); private set
    var more by mutableStateOf<List<Meta>>(emptyList()); private set
    var atEnd by mutableStateOf(false); private set
    var endLeft by mutableStateOf<Int?>(null); private set
    /** Where the line is held, or where a jump leads. */
    var scrubbing by mutableStateOf<Long?>(null)

    val resting: Boolean get() = !wanted || ended
    val awaiting: Boolean get() = !cameUp
    val next: Video? get() = request.next
    val sleep get() = FilmKeeper.sleep

    /** What the picture and the sound are, when the profile wants it by the name. */
    val badges: List<QualityMark> get() {
        if (!cameUp || !settings.showsQuality) return emptyList()
        val light = exo.videoFormat?.let {
            when {
                it.sampleMimeType == MimeTypes.VIDEO_DOLBY_VISION -> QualityMark.Light.DolbyVision
                it.colorInfo?.colorTransfer == C.COLOR_TRANSFER_ST2084 -> QualityMark.Light.Hdr
                it.colorInfo?.colorTransfer == C.COLOR_TRANSFER_HLG -> QualityMark.Light.Hlg
                else -> null
            }
        }
        val sound = exo.audioFormat
        val heard = when (sound?.sampleMimeType) {
            MimeTypes.AUDIO_E_AC3_JOC -> QualityMark.Heard.Atmos
            MimeTypes.AUDIO_E_AC3 -> QualityMark.Heard.DigitalPlus
            MimeTypes.AUDIO_TRUEHD -> QualityMark.Heard.TrueHd
            MimeTypes.AUDIO_AC3 -> QualityMark.Heard.Digital
            MimeTypes.AUDIO_DTS, MimeTypes.AUDIO_DTS_HD, MimeTypes.AUDIO_DTS_EXPRESS -> QualityMark.Heard.Dts
            else -> null
        }
        return QualityMark.playing(size.width, size.height, light, heard, sound?.channelCount ?: 0, request.source.raw as? ParsedStream)
    }

    // ---- What it remembers of this film

    private val gave = GiveWay()
    private val place = PlaceKeeper(now())
    private val run = SeekRun()
    private var unattended = Unattended(settings.stillWatchingAfter)
    private var scrobbler: Scrobbler? = null
    private var anime: AnimeWatch? = null
    private var places: app.harbor.tv.PlaceKeeper? = null
    private val childs = SecondsSeen()
    private var segments: List<SkipSegment> = emptyList()
    private var skipped = SkippedSegments()
    private var offered: String? = null
    private var offeredAt = 0L
    private var putAway = false
    private var plan: UpNextPlan? = null
    private var upNextDismissed = false
    private var endRule = EndScreenRule()
    private var endTitles: Int? = null
    private var asksForMore = false
    private var endUntil: Long? = null
    private var stays = false
    private var nearEnd: Boolean? = null
    private var mended = false
    private var brokeDown = false
    private val steady = SteadyRun()
    private var clipChecked = false
    private var looksUpSkips = false
    private var opened: OpenedFilm? = null
    private val opening = Opening(scope, ::hand) { e ->
        if (e !is OpenFailure) Log.w(LOG, "no link: ${e.javaClass.simpleName}")
        if (e is OpenFailure) failed(null, e) else failed(0)
    }
    private var askedFrom: Long by opening::from
    /** The viewer said yes to mobile data over the limit, for as long as the player is open. */
    private var mayMobile = false
    /** The film was on the mobile network already when the limit was reached: it is seen to its end. */
    private var seenOut = false
    private var wasMobile = host.onMobile
    /** What was to be asked besides. */
    private var askedNext: PlayerPrompt? = null
    private var label = Meter.Label(UsageBook.Kind.film)
    private var played = 0L
    private var askedAt = 0L
    private var lastTouch = now()
    /** What holds the controls: a finger on the line, for one. */
    private var holds = 0
    private var speedBefore: Float? = null

    private var skipWork: Job? = null
    private var startWork: Job? = null
    private var jumpWork: Job? = null
    private var toastWork: Job? = null
    private var filmWork: Job? = null
    private var begun = false

    private fun now() = SystemClock.elapsedRealtime()

    fun start() {
        exo.addListener(listener)
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName)
        session = MediaSession.Builder(context, FilmRemote(this, exo)).setId(request.id).apply {
            if (open != null) setSessionActivity(PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        }.build()
        val from = request.startMs ?: host.placeOf(request)
        if (from > 30_000 && settings.asksToResume) prompt = PlayerPrompt.Resume(host.toldPlace(request, from))
        load(request, from)
        scope.launch { while (true) { delay(250); tick() } }
    }

    private fun load(r: PlaybackRequest, from: Long, again: Boolean = false) {
        val another = r.videoId != request.videoId || r.playId != request.playId || !begun
        gave.begin(r)
        request = r
        gaveWay = gave.times
        cameUp = false; clipChecked = false; failure = null; pill = null; stays = false; ended = false
        mended = again; brokeDown = again
        if (another) beginFilm()
        picker = null; pictures.close()
        open(from, again)
    }

    /** All that belongs to the film and not to the source it comes from. */
    private fun beginFilm() {
        begun = true; seenOut = false
        val r = request
        settings = host.settings(r)
        filmWork?.cancel(); skipWork?.cancel()
        finishTelling()
        val point = host.watchedPoint(r)
        scrobbler = Scrobbler(point) { action, percent -> host.scrobble(r, action, percent) }
        anime = AnimeWatch(point) { ready -> host.animeProgress(r, ready) }
        places = host.places(r)
        position = 0; duration = 0; buffered = 0
        segments = emptyList(); skipped = SkippedSegments(); offered = null; activeSkip = null; undo = null
        looksUpSkips = false
        plan = null; upNextLeft = null; upNextDismissed = false
        endRule = EndScreenRule(); endTitles = null; asksForMore = false; more = emptyList(); atEnd = false; endLeft = null; endUntil = null
        nearEnd = null
        chapters = emptyList()
        shiftSubtitles(0); shiftSound(0)
        speed = host.speedFor(r)
        exo.setPlaybackSpeed(speed)
        addonSubtitles = null
        cues = emptyList()
        if (desk != null) return seekSubtitles()
        filmWork = scope.launch { addonSubtitles = (r.source.subtitles + host.subtitles(r)).distinctBy { it.url }; picker?.carry(addonSubtitles) }
    }

    /** Subtitles for this film, by the file it comes from. */
    private fun seekSubtitles() {
        val r = request
        val plan = trackPlan(host.trackDefaults(), host.showTracks(r), r.anime)
        val named = host.subtitleSearch?.sources?.langs.orEmpty()
        val langs = plan.text.flatMap { key -> named.filter { langKey(it) == key }.ifEmpty { listOf(SubLang.normalize(key)) } }.distinct()
        desk?.begin(host.subtitleFilm(r), langs, settings.subtitles.copy(textOff = plan.textOff))
    }

    // ---- Opening the source

    private fun open(from: Long, again: Boolean) {
        askedAt = now(); opened = null
        // The film before must not play on under the loader.
        exo.stop()
        val r = request
        if (!r.saved && host.asksOnMobile && !mayMobile && !seenOut) return askMobile(from)
        opening.begin(from) { host.open(r.source, r, again) }
    }

    private fun askMobile(from: Long) {
        opening.stop()
        askedFrom = from
        prompt.takeIf { it != null && it !is PlayerPrompt.Mobile }?.let { askedNext = it }
        prompt = PlayerPrompt.Mobile
    }

    /** From Wi-Fi to the mobile network in the middle of it: asked as at the beginning. */
    private fun watchMobile() {
        val mobile = host.onMobile
        val came = mobile && !wasMobile
        wasMobile = mobile
        if (!mobile || mayMobile || seenOut || request.saved || prompt != null || opened == null || !host.asksOnMobile) return
        if (!came) { seenOut = true; return }
        val at = if (cameUp) position else askedFrom
        save()
        cameUp = false; opened = null
        exo.stop()
        askMobile(at)
    }

    /** How long of it was played, for what an hour of it costs. */
    private fun countTime(now: Long) {
        val before = played
        played = if (exo.isPlaying) now else 0
        val url = opened?.url?.toHttpUrlOrNull() ?: return
        if (before == 0L || played == 0L || !Meter.shared.counts(url.host)) return
        Meter.shared.add(label, seconds = (now - before) / 1e3 * exo.playbackParameters.speed, mobile = host.onMobile)
    }

    private fun hand(film: OpenedFilm, from: Long) {
        opened = film
        val r = request
        // Another source of the same video keeps the addon's subtitle, in its first prepare.
        val seed = FilmKeeper.prefs.textSub?.takeIf { FilmKeeper.prefs.textVideo == r.videoId && Uri.parse(it.url).let { u -> u.scheme != "file" || File(u.path.orEmpty()).exists() } }
        player.headers = film.headers
        label = Meter.Label(UsageBook.Kind.film, host.use(r))
        player.label = label
        // Beside the film, not of it: they would make an hour of it look dearer.
        pictures.label = label.copy(kind = UsageBook.Kind.other)
        val look = settings.look
        player.styled.bare = { look.hidesNotes(it.language, forced = it.selectionFlags and C.SELECTION_FLAG_FORCED != 0) }
        player.foreign = setOfNotNull(seed?.let { Uri.parse(it.url) })
        val show = host.showTracks(r)
        picker = TrackPicker(
            exo, FilmKeeper.prefs, r.videoId,
            plan = trackPlan(host.trackDefaults(), show, r.anime),
            addonsFirst = show?.text != null && show.text != OFF_KEY,
            remember = { change -> if (!quiet) host.rememberTracks(r, change) },
            blocked = settings.blockedWords,
            forcedWithNativeAudio = settings.forcedWithNativeAudio && show?.text == null,
        ).also { p -> seed?.let(p::seed) }
        exo.trackSelectionParameters = exo.trackSelectionParameters.buildUpon().clearOverrides().setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false).build()
        val item = MediaItem.Builder().setMediaId(r.videoId).setUri(film.url).setMediaMetadata(said(r))
            .setSubtitleConfigurations(listOfNotNull(seed?.let(TrackPicker::config))).build()
        exo.setMediaItem(item, from.coerceAtLeast(0))
        exo.prepare()
        ready()
    }

    private fun said(r: PlaybackRequest): MediaMetadata = MediaMetadata.Builder()
        .setTitle(r.episode?.label ?: r.title.name)
        .setArtist(r.episode?.let { r.title.name + " · " + tr("S{s} E{e}", "s" to it.season, "e" to it.episode) } ?: r.title.releaseInfo)
        .setArtworkUri(openPicture(r.title.poster, r.title.background, posterOf(r.title.id))?.let(Uri::parse))
        .setMediaType(if (r.isMovie) MediaMetadata.MEDIA_TYPE_MOVIE else MediaMetadata.MEDIA_TYPE_TV_SHOW).build()

    /** Lets it run where it is wanted, seen or heard, and nothing is asked. */
    private fun ready() {
        val on = wanted && prompt == null && (!audience.unseen || audience.soundAlone)
        if (on && !ears.ask()) { wanted = false; exo.playWhenReady = false; return }
        // Android may have ended it during a long pause, and the lock screen's control with it.
        if (on) runCatching { context.startService(Intent(context, FilmService::class.java)) }
        exo.playWhenReady = on
    }

    private fun failed(status: Int?, why: OpenFailure? = null, cantDecode: Boolean = false, unplayable: Boolean = false) {
        val at = if (cameUp && position > 5_000) position else askedFrom
        // The link may only have run out, or the line broken once.
        if (!brokeDown && why == null && !cantDecode) { brokeDown = true; mended = true; return open(at, again = true) }
        if (!cameUp && request.auto) {
            // A debrid service that has no link says nothing against the source.
            if (why == null) host.passedOver(request, "load-failed")
            gave.next(request)?.let { Log.i(LOG, "source gave way to the next"); return load(it, at) }
        }
        host.broke(request)
        askedFrom = at
        exo.stop()
        failure = why?.words?.let { SourceError(tr("Harbor couldn't play this source"), it, why.wantsService) } ?: SourceError.of(status, exhausted = gave.times > 0 && !cameUp, unplayable)
        controlsShown = true
    }

    fun retry() { failure = null; brokeDown = false; cameUp = false; open(askedFrom, again = true) }

    /** The same film from somewhere else, at the place it is at. */
    fun swap(s: FilmSource) {
        if (s.key == request.source.key) return
        panel = null
        val at = if (cameUp && position > 5_000) position else askedFrom
        save()
        load(request.copy(source = s, others = emptyList(), auto = false, standsIn = false), at)
    }

    private val listener = object : Player.Listener {
        override fun onPlaybackStateChanged(state: Int) {
            buffering = state == Player.STATE_BUFFERING
            ended = state == Player.STATE_ENDED
            if (exo.duration > 0) duration = exo.duration
        }

        override fun onRenderedFirstFrame() {
            if (opened == null || cameUp) return
            cameUp = true; pill = null; failure = null
            host.started(request)
            // It may have come from another source than the one the search began with.
            if (desk != null && desk.finder.playing?.url != host.subtitleFilm(request).url) { seekSubtitles(); desk.onlyForced(picker?.native == true); desk.ready() }
            effects.apply(host.soundProfile(), host.evenLoudness())
        }

        override fun onVideoSizeChanged(videoSize: VideoSize) { size = videoSize }
        override fun onCues(cueGroup: CueGroup) { cues = cueGroup.cues; cuesFrom = cueGroup.presentationTimeUs / 1_000 }

        override fun onTracksChanged(tracks: Tracks) {
            if (opened == null) return
            val picture = tracks.groups.filter { it.type == C.TRACK_TYPE_VIDEO }
            // Media3 would play the sound of a picture this phone can't decode.
            // One it doesn't even know, ProRes for one, isn't among the tracks at all: a film always has a picture.
            if (!tracks.isEmpty && picture.none { it.isSupported }) return failed(null, cantDecode = true, unplayable = true)
            picker?.onTracks(tracks)
            // The desk asks the addons itself.
            picker?.carry(if (desk == null) addonSubtitles else emptyList())
            if (tracks.groups.isNotEmpty()) { desk?.onlyForced(picker?.native == true); desk?.ready() }
        }

        override fun onPlayerError(error: PlaybackException) {
            Log.w(LOG, "playback failed: ${error.errorCodeName}")
            val http = generateSequence<Throwable>(error) { it.cause }.filterIsInstance<HttpDataSource.InvalidResponseCodeException>().firstOrNull()
            val network = error.errorCode == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED || error.errorCode == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT
            failed(http?.responseCode ?: if (network) 0 else null, cantDecode = error.errorCode in 4000..4999, unplayable = error.errorCode in BEYOND)
        }
    }

    // ---- The tick

    private fun tick() {
        if (closed) return
        val now = now()
        // A child's day is counted while the film is on screen or heard.
        if (host.kid && childs.due(!audience.unseen || !resting, now) && host.watchedASecond()) return close()
        // Out of sight no picture can come, so nothing is said against its source.
        if (audience.unseen || prompt is PlayerPrompt.Mobile) askedAt = now
        watchMobile()
        countTime(now)
        if (awaiting && failure == null) {
            val waited = now - askedAt
            pill = StreamPill.at(waited, brokeDown)
            val limit = settings.giveWayAfterSec
            if (limit != null && request.auto && waited > limit * 1_000L) gave.next(request)?.let { host.passedOver(request, "load-failed"); return load(it, askedFrom) }
            if (waited > SILENT && !request.saved) failure = SourceError.of(0, exhausted = false).copy(silent = true)
        }
        if (opened == null || exo.playbackState == Player.STATE_IDLE) return
        position = exo.currentPosition; buffered = exo.bufferedPosition
        if (exo.duration > 0) duration = exo.duration
        if (!cameUp) return
        val pos = position; val dur = duration
        if (steady.look(exo.isPlaying, now)) { mended = false; brokeDown = false }

        if (!clipChecked && request.auto && dur > 0) {
            clipChecked = true
            if (PlaceholderClip.standsIn(dur, minutes(request.title.runtime), request.anime)) {
                host.passedOver(request, "stub_${dur / 1_000}s", clip = true)
                val other = gave.next(request)
                if (other != null) { say(tr("Last source wasn't actually cached on your debrid yet. Trying another.")); return load(other, askedFrom) }
                exo.stop()
                failure = SourceError(tr("Harbor couldn't play this source"), tr("Last source wasn't actually cached on your debrid yet. Pick another from the list."))
                return
            }
        }
        if (nearEnd == null && dur > 0) nearEnd = pos.toDouble() / dur >= maxOf(0.8, host.watchedPoint(request) ?: 0.0)
        if (sleep.due()) { rest(); say(tr("Sleep timer") + " · " + tr("Paused")) }
        if (!looksUpSkips && dur > 0) lookUpSkips(dur)
        if (settings.seekPictures) opened?.let { pictures.follow(it, request, FilmPace(pos / 1e3, dur / 1e3, (buffered - pos) / 1e3, moves = buffering || (scrubbing != null && holds == 0), seen = !audience.unseen && !inWindow, exo.videoDecoderCounters?.droppedBufferCount ?: 0)) }

        skips(pos, dur)
        upNext(pos, dur)
        if (place.tick(resting, now)) save()
        if (resting) { scrobbler?.paused(pos, dur); places?.paused(pos, dur) } else { scrobbler?.playing(pos, dur); anime?.at(pos, dur); places?.playing(pos, dur) }
        if (!stays) end(pos, dur)
        if (closed) return

        if (resting && !rested) touch()
        rested = resting
        if (resting || holds > 0 || panel != null || prompt != null) lastTouch = now
        if (controlsShown && scrubbing == null && now - lastTouch > STAYS) controlsShown = false
    }
    private var rested = false

    private fun skips(pos: Long, dur: Long) {
        val now = now(); val rules = settings.skips
        val s = activeSegment(segments, pos)
        if (s != null && !cardStandsFor(s, plan)) {
            if (prompt == null && autoSkips(s, rules, plan) && skipped.first(s)) perform(s)
            else {
                val key = "${s.kind}:${s.startMs}:${s.endMs}"
                if (offered != key) { offered = key; offeredAt = now; putAway = false }
                if (rules.hideAfterSec > 0 && now - offeredAt > rules.hideAfterSec * 1_000L) putAway = true
                activeSkip = s.takeIf { !putAway && skipButtonWanted(s, rules, skipped) }
            }
        } else { offered = null; activeSkip = null }
        if (undo != null && now > undoUntil) undo = null
        if (dur <= 0) return
        plan = upNextPlan(segments, dur, nextEpisodeLeadMs(settings.nextLeadSec, dur), next != null, settings.autoPlayNext, rules.autoOutro)
    }
    private var undoUntil = 0L

    private fun upNext(pos: Long, dur: Long) {
        val p = plan
        // The sleep timer ends the evening here: nothing is offered after it.
        if (p != null && (sleep.mode as? SleepTimer.Episodes)?.left != 1 && upNextDue(p, pos, dur) && !upNextDismissed) {
            upNextLeft = upNextLeftMs(p, pos, dur) ?: -1
            if (upNextLeft == 0L && !resting) goOn()
        } else {
            upNextLeft = null
            if (p != null && pos < p.showAtMs) upNextDismissed = false
        }
    }

    private fun end(pos: Long, dur: Long) {
        // One that broke off is mended first.
        if (ended && !request.saved && !mended && endedEarly(pos, dur)) { mended = true; cameUp = false; return open(pos, again = true) }
        val last = next == null || !settings.autoPlayNext
        if (last && settings.endScreen && prompt == null && starting == null && !inWindow && !audience.unseen) {
            if (!asksForMore && pos > 60_000) { asksForMore = true; val r = request; scope.launch { val found = runCatching { host.moreLike(r) }.getOrDefault(emptyList()); if (request.videoId == r.videoId) { more = found; endTitles = found.size } } }
            when (endRule.look(pos, dur, ended, endTitles)) {
                EndScreenRule.Step.Show -> {
                    panel = null; controlsShown = false; atEnd = true
                    if (settings.endCountdownSec > 0) endUntil = now() + settings.endCountdownSec * 1_000L
                }
                EndScreenRule.Step.Close -> return close()
                EndScreenRule.Step.Away -> atEnd = false
                EndScreenRule.Step.None -> {}
            }
            endUntil?.let { until -> endLeft = ((until - now() + 999) / 1_000).toInt().coerceAtLeast(0); if (endLeft == 0) return close() }
            if (atEnd) return
        }
        if (!ended || starting != null || prompt != null) return
        when (if (sleep.episodeEnded()) FilmEnd.Stay else FilmEnd.of(dur, next != null, settings.autoPlayNext, nearEnd == true)) {
            FilmEnd.Next -> goOn()
            FilmEnd.Close -> close()
            FilmEnd.Stay -> { stays = true; controlsShown = true }
        }
    }

    private fun minutes(runtime: String?): Int? {
        val n = Regex("\\d+").findAll(runtime ?: return null).map { it.value.toInt() }.toList()
        return if (runtime.contains('h') && n.isNotEmpty()) n[0] * 60 + (n.getOrNull(1) ?: 0) else n.firstOrNull()
    }

    private fun lookUpSkips(dur: Long) {
        looksUpSkips = true
        val r = request; val url = opened?.url ?: return
        skipWork = scope.launch {
            launch { chapters = Chapters.of(url) }
            host.skips(r, dur, url).collect { segments = it }
        }
    }

    // ---- Fingers and buttons

    fun touch() {
        lastTouch = now(); unattended.touched()
        if (!controlsShown && !atEnd && !inWindow) controlsShown = true
    }

    /** Something has a finger on it: the controls stay for as long. */
    fun hold(on: Boolean) { holds = (holds + if (on) 1 else -1).coerceAtLeast(0); touch() }

    fun open(p: Panel) { panel = p; touch() }
    fun closePanels() { panel = null; touch() }

    fun run() { if (failure != null) return; if (ended) { exo.seekTo(0); stays = false }; hear(Event.Play) }
    fun rest() = hear(Event.Pause)

    fun hear(e: Event) {
        for (o in audience.hear(e, playing = wanted && !ended)) when (o) {
            Order.Play -> { wanted = true; ready() }
            Order.Pause -> { wanted = false; exo.playWhenReady = false }
            Order.Save -> save()
        }
    }

    /** The small window's part, told at once where a frame would be too late. */
    internal var window: Window? = null

    /** While a file is chosen the film rests, and doesn't go into the small window; then it goes on. */
    fun aside(on: Boolean) { hear(if (on) Event.Aside else Event.Returned); if (on) window?.tell() }

    fun windowChanged(on: Boolean) {
        inWindow = on
        if (on) { panel = null; controlsShown = false; hear(Event.WindowOpens) }
    }
    fun windowClosed() { inWindow = false; hear(Event.WindowClosed) }

    /** Presses that follow one another add up; the line goes along at once, the picture when they rest. */
    fun go(by: Long) {
        if (duration <= 0) return
        touch()
        val now = run.press(by, scrubbing ?: position, duration, now())
        if (now) return settle(run.target)
        val to = run.target
        scrubbing = to
        jumpWork?.cancel()
        jumpWork = scope.launch { delay(SeekRun.REST); settle(to) }
    }

    /** The line was let go: it stays there until the picture has come after it. */
    fun settle(at: Long) {
        jumpWork?.cancel()
        val to = at.coerceIn(0, maxOf(duration, 0))
        if (ended) { stays = false; ended = false }
        exo.seekTo(to)
        scrubbing = to
        // The person's own move: there is nothing left to take back.
        if (undo?.segments?.any { it.endMs == to } != true) undo = null
        val hold = SeekHold(to, now())
        jumpWork = scope.launch {
            do delay(60) while (!hold.over(exo.currentPosition, now()))
            position = exo.currentPosition
            scrubbing = null
        }
    }

    fun pickSpeed(s: Float) {
        speed = s; exo.setPlaybackSpeed(s)
        host.setSpeedFor(request, s)
    }

    /** Double speed for as long as a finger stays. False when it isn't to be had. */
    fun faster(on: Boolean): Boolean {
        if (!on) { val back = speedBefore ?: return false; speedBefore = null; held = null; exo.setPlaybackSpeed(back); return true }
        if (speedBefore != null || resting || awaiting) return false
        speedBefore = speed
        heldSpeed(speed).let { held = it; exo.setPlaybackSpeed(it) }
        return true
    }

    fun fill(on: Boolean) { if (on != fills) { fills = on; host.fills = on } }

    fun shiftSubtitles(ms: Long) {
        player.subtitles.ms = ms; subtitleShift = player.subtitles.ms
        // Moved later than now, the lines on screen haven't come yet; the player brings them again.
        if (cues.isNotEmpty() && exo.currentPosition - subtitleShift < cuesFrom) cues = emptyList()
    }
    private var cuesFrom = 0L
    fun shiftSound(ms: Long) { player.sound.ms = ms; soundShift = player.sound.ms }

    /** A subtitle from outside of the film, put on now and kept for the video. */
    fun use(s: AddonSubtitle) { player.foreign += Uri.parse(s.url); picker?.pick(s) }

    internal fun put(s: AddonSubtitle) = quietly { use(s) }
    internal fun quietly(pick: TrackPicker.() -> Unit) { quiet = true; try { picker?.pick() } finally { quiet = false } }

    /** Settings changed over the film, in use at once. */
    fun change(to: Map<String, JsonElement?>) { host.change(to); settings = host.settings(request) }

    fun say(words: String) {
        toast = words
        toastWork?.cancel()
        toastWork = scope.launch { delay(3_500); toast = null }
    }

    // ---- Skips

    private fun perform(s: SkipSegment) {
        if (skipsToNext(s, duration, next != null)) return goOn(byHand = false)
        undo = undoAfter(s, position, undo); undoUntil = now() + UNDO_SKIP_MS
        activeSkip = null
        settle(s.endMs)
    }

    fun skipNow() {
        val s = activeSkip ?: return
        skipped.first(s); touch()
        if (skipsToNext(s, duration, next != null)) playNext() else perform(s)
    }

    /** Back to before the skip; the segment then only offers its button. */
    fun undoSkip() {
        val u = undo ?: return
        u.segments.forEach(skipped::undo)
        undo = null; touch()
        settle(u.backToMs)
    }

    // ---- Episodes

    /** The next episode by itself, unless nobody has touched a thing for as many as the profile allows. */
    private fun goOn(byHand: Boolean = false) {
        if (prompt != null || starting != null) return
        if (!byHand && unattended.asks()) {
            rest()
            prompt = PlayerPrompt.StillWatching(System.currentTimeMillis() + 45_000)
            scope.launch { delay(45_000); if (prompt is PlayerPrompt.StillWatching) close() }
            return
        }
        next?.let(::start)
    }

    fun playNext() { touch(); next?.let(::start) }
    fun dismissUpNext() { upNextDismissed = true; upNextLeft = null; touch() }

    /** What was to come next is called off: the film stays, also on its last picture. */
    fun cancelStart() {
        startWork?.cancel(); starting = null
        dismissUpNext()
        if (ended) stays = true
    }

    /** An episode chosen by hand. */
    fun play(v: Video) {
        if (v.id == request.videoId) { settle(0); run(); return closePanels() }
        if ((sleep.mode as? SleepTimer.Episodes)?.left == 1) sleep.mode = SleepTimer.Off
        touch(); start(v)
    }

    private fun start(v: Video) {
        if (starting != null) return
        starting = v.id
        save()
        val now = request
        startWork = scope.launch {
            val found = try { host.find(v, now) } catch (e: CancellationException) { throw e } catch (_: Exception) { null }
            starting = null
            if (found == null) {
                say(tr("Could not find a source for the next episode."))
                stays = ended; upNextDismissed = true
                return@launch
            }
            // Going on from the credits sees the episode off.
            panel = null; wanted = true
            load(found, found.startMs ?: host.placeOf(found))
        }
    }

    /** The first choice of a question, or its other one. */
    fun answer(yes: Boolean) {
        val asked = prompt ?: return
        prompt = null; touch()
        when (asked) {
            is PlayerPrompt.Resume -> { if (!yes) { askedFrom = 0; if (opened != null) exo.seekTo(0) }; run() }
            is PlayerPrompt.StillWatching -> if (yes) { next?.let(::start); if (!ended) run() } else close()
            is PlayerPrompt.Mobile -> {
                if (!yes) return close()
                mayMobile = true
                prompt = askedNext; askedNext = null
                open(askedFrom, again = false)
            }
        }
    }

    fun touchEnd() { endUntil = null; endLeft = null }
    fun open(m: Meta) { close(); host.openTitle(m) }

    // ---- Leaving

    fun save() {
        val dur = duration
        // A placeholder clip is not the film: nothing is kept of it.
        if (!cameUp || dur <= 0 || PlaceholderClip.tooShort(dur)) return
        place.saved(now())
        host.save(request, reached(), dur)
    }

    /** Going on from the credits, or running out, sees an episode off: a point past them would never be reached. */
    private fun reached(): Long = if (ended || (starting != null && plan?.let { position >= it.showAtMs } == true)) duration else scrubbing ?: position

    private fun finishTelling() {
        if (duration > 0) { scrobbler?.finished(reached(), duration); places?.finished(reached(), duration) }
        scrobbler = null; anime = null; places = null
    }

    fun close() {
        if (closed) return
        save()
        finishTelling()
        closed = true
        scope.cancel()
        ears.stop(); pictures.close(); effects.release()
        exo.removeListener(listener)
        session?.release(); session = null
        sleep.mode = SleepTimer.Off
        context.stopService(Intent(context, FilmService::class.java))
        // Its picture runs on under the page that comes in, without its sound.
        exo.volume = 0f
        android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({ player.release() }, 420)
        FilmKeeper.ended(this)
    }

    private companion object {
        const val LOG = "HarborPlayer"
        /** More than the phone's decoders do, whatever the file holds. */
        val BEYOND = setOf(PlaybackException.ERROR_CODE_DECODER_INIT_FAILED, PlaybackException.ERROR_CODE_DECODING_FORMAT_EXCEEDS_CAPABILITIES, PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED)
        /** The controls after the last thing done with them. */
        const val STAYS = 4_000L
        /** Without a word from the source for this long: said, though it goes on trying under the card. */
        const val SILENT = 45_000L
    }
}
