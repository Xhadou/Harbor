package app.harbor.phone.sources

import app.harbor.core.base.tr
import app.harbor.core.debrid.DebridCenter
import app.harbor.core.debrid.DebridDesk
import app.harbor.core.debrid.PastedLink
import app.harbor.core.debrid.ServiceTrouble
import app.harbor.core.debrid.TorrentSource
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.picker.PickTrouble
import app.harbor.core.streams.ParsedStream
import app.harbor.phone.base.SettingsOpening
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.base.Way
import app.harbor.phone.player.AppFilmHost
import app.harbor.phone.player.FilmSource
import app.harbor.phone.player.OpenFailure
import app.harbor.phone.player.OpenedFilm
import app.harbor.phone.player.PlaybackRequest
import app.harbor.phone.player.SubtitleSources
import app.harbor.tv.AppModel
import app.harbor.tv.Meta
import app.harbor.tv.SkipSegment
import app.harbor.tv.SkipTimes
import app.harbor.tv.Video
import java.io.File
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.emptyFlow

/**
 * Makes of a picked source what the player can open (streams/resolve.ts): a link as it is, with what its server
 * wants to be told, or the link a debrid service gives for a torrent. A saved film is its file.
 */
class SourceOpener(private val center: SourceCenter) {
    private var trouble: Pair<String, ServiceTrouble>? = null

    private fun trouble(of: PlaybackRequest): ServiceTrouble =
        trouble?.takeIf { it.first == of.videoId }?.second ?: ServiceTrouble(center.host.debrids).also { trouble = of.videoId to it }

    suspend fun open(s: FilmSource, r: PlaybackRequest, again: Boolean): OpenedFilm {
        (s.raw as? DownloadItem)?.let { return OpenedFilm(File(it.path).toURI().toString()) }
        val source = s.raw as? ParsedStream ?: throw OpenFailure()
        val stream = source.stream
        val url = stream.url
        if (!url.isNullOrEmpty() && url != "#") return OpenedFilm(url, headersOf(stream))
        // A phone has no way to a YouTube video's own file that lasts.
        if (!stream.ytId.isNullOrEmpty()) throw OpenFailure(PickerWords.trouble("youtube-only"))
        if (TorrentSource.of(stream) == null) throw OpenFailure(PickerWords.trouble(PickTrouble.code(stream, services = true, peers = false) ?: "no-source"))
        return OpenedFilm(link(source, r, again))
    }

    private suspend fun link(s: ParsedStream, r: PlaybackRequest, again: Boolean): String {
        val trouble = trouble(r)
        var anew = again
        while (true) {
            try {
                return center.host.debrids.open(s, center.hint(r), anew).link.url
            } catch (e: DebridCenter.NoService) {
                throw OpenFailure(e.words, wantsService = true)
            } catch (e: DebridDesk.Refused) {
                when (val step = trouble.refused(e, r.auto && r.others.isNotEmpty())) {
                    ServiceTrouble.Step.TryAnother -> throw OpenFailure()
                    is ServiceTrouble.Step.AskAgain -> { delay(step.afterMs); anew = true }
                    is ServiceTrouble.Step.Say -> throw OpenFailure(step.words)
                }
            }
        }
    }

    /** Its first picture is there. */
    fun plays(r: PlaybackRequest) {
        trouble(r).plays()
        center.host.playing = (r.source.raw as? DownloadItem)?.path
        center.noteHistory(r)
        (r.source.raw as? ParsedStream)?.let { center.failed.remove(it.stream); center.dead.clear(it.stream) }
    }

    fun passedOver(r: PlaybackRequest, why: String, clip: Boolean) {
        val s = r.source.raw as? ParsedStream ?: return
        center.dead.mark(s.stream, why)
        if (clip) center.dropHistory(r)
    }

    fun broke(r: PlaybackRequest) { (r.source.raw as? ParsedStream)?.let { center.failed.add(it.stream) } }

    /** The video as a search for its sources has it. */
    fun asked(r: PlaybackRequest) = SourcesRequest(r.title, r.videoId, r.episode)

    /** All sources of the video that plays, best first, while they come in. */
    fun sources(r: PlaybackRequest): Flow<List<FilmSource>> = channelFlow {
        val desk = SourceDesk(center)
        desk.onFound = { found -> trySend(found.playable.map { center.filmSource(it.parsed) }) }
        desk.run(asked(r), partial = true)
    }

    /** Another episode, ready to play: from its file, from the release that plays now where its addon has it, else the best source. */
    suspend fun find(v: Video, like: PlaybackRequest): PlaybackRequest? {
        center.host.downloads?.saved(like.title.id, v.id)?.let { return saved(it, like.title) }
        val r = SourcesRequest(like.title, v.id, v)
        val found = center.automatic(r)
        val (pick, others) = center.starting(found.order) ?: return null
        return center.request(pick.parsed, r, like.title, others, found.standsIn)
    }

    companion object {
        /** A finished download. `meta`: the title's page, or what the downloads alone know of it (`offlineMeta`). */
        fun saved(d: DownloadItem, meta: Meta, startMs: Long? = null) = PlaybackRequest(
            title = meta, playId = d.titleId, videoId = d.videoId,
            source = FilmSource(key = d.path, title = d.label.orEmpty(), detail = tr("Saved offline"), raw = d), startMs = startMs, saved = true,
        )
    }
}

/** The player's host with the profile's own sources: addons, debrid services and downloads. `way`: the pages the player leads to. */
open class SourceFilmHost(model: AppModel, protected val center: SourceCenter, private val way: Way? = null, subtitles: SubtitleSources? = null) : AppFilmHost(model, way, subtitles) {
    protected val opener = SourceOpener(center)

    /** A pasted link nobody knows the title of: nothing of it is kept or sent anywhere. */
    private fun own(r: PlaybackRequest) = PastedLink.isOwnId(r.title.id)

    override suspend fun open(s: FilmSource, r: PlaybackRequest, again: Boolean): OpenedFilm = opener.open(s, r, again)
    override fun use(r: PlaybackRequest) = if (own(r)) null else super.use(r)
    override fun placeOf(r: PlaybackRequest): Long = if (center.flag("resumePlayback") && !own(r)) super.placeOf(r) else 0
    override fun started(r: PlaybackRequest) { if (!own(r)) super.started(r); opener.plays(r) }
    override fun save(r: PlaybackRequest, positionMs: Long, durationMs: Long) { if (!own(r)) super.save(r, positionMs, durationMs) }
    override fun scrobble(r: PlaybackRequest, action: String, percent: Double) { if (!own(r)) super.scrobble(r, action, percent) }
    override fun places(r: PlaybackRequest) = if (own(r)) null else super.places(r)
    /** What the title doesn't say is looked up only for who wants the times. */
    override fun skips(r: PlaybackRequest, durationMs: Long, url: String): Flow<List<SkipSegment>> =
        if (own(r) || !model.skipSettings().on) super.skips(r, durationMs, url)
        else SkipTimes.fetch(r.videoId, durationMs, model.introDbKey(), url) { center.skipFinder.find(r.title, r.playId, r.videoId) }
    override fun animeProgress(r: PlaybackRequest, ready: Boolean) { if (!own(r)) super.animeProgress(r, ready) }
    override fun passedOver(r: PlaybackRequest, why: String, clip: Boolean) = opener.passedOver(r, why, clip)
    override fun broke(r: PlaybackRequest) = opener.broke(r)
    override fun sources(r: PlaybackRequest): Flow<List<FilmSource>> = if (own(r)) emptyFlow() else opener.sources(r)
    override suspend fun find(v: Video, like: PlaybackRequest): PlaybackRequest? = opener.find(v, like)

    override fun openTitle(m: Meta) { way?.run { film = null; sources = null; open(m, null) } }
    override fun chooseSource(r: PlaybackRequest) { way?.run { film = null; sources = opener.asked(r) } }
    override fun openDebridSettings() { if (center.canOpenSettings) way?.run { film = null; sources = null; settings = SettingsOpening("streaming") } }
}
