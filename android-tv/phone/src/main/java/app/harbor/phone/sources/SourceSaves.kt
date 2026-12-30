package app.harbor.phone.sources

import app.harbor.core.debrid.DebridDesk
import app.harbor.core.debrid.SourceRoute
import app.harbor.core.debrid.TorrentSource
import app.harbor.core.downloads.BestDownload
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.downloads.SeasonHost
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.EpisodeHint
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.StreamParser
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.downloads.DownloadAccount
import app.harbor.phone.player.OpenFailure
import app.harbor.tv.Meta
import app.harbor.tv.Video
import kotlinx.coroutines.CancellationException

/** What the downloads ask of the profile that is on: another one's rest until it is back. */
class SourceSaves(private val center: (owner: String?) -> SourceCenter?) : DownloadAccount {
    private fun of(d: DownloadItem) = center(d.owner) ?: throw CancellationException("another profile")
    private fun numbers(d: DownloadItem) = d.season?.let { s -> d.episode?.let { EpisodeHint(s, it) } }

    override suspend fun link(item: DownloadItem): String? = try {
        of(item).host.debrids.downloadLink(StreamParser.parse(item.source.stream), item.source.held == true, numbers(item))?.url
    } catch (e: DebridDesk.Refused) { throw OpenFailure(PickerWords.trouble(e.code)) }

    override suspend fun forgetLink(item: DownloadItem) =
        of(item).host.debrids.current().forget(StreamParser.parse(item.source.stream), numbers(item))

    override suspend fun sources(item: DownloadItem): List<AddonStream> {
        val c = of(item)
        val title = c.host.downloads?.offlineMeta(item) ?: Meta(id = item.titleId, type = item.type, name = item.name)
        val video = numbers(item)?.let { Video(id = item.videoId, title = item.episodeName, season = it.season ?: 0, episode = it.episode ?: 0) }
        return SourceDesk(c).apply { run(SourcesRequest(title, item.videoId, video), partial = false, again = true) }.found.playable.map { it.parsed.stream }
    }
}

/** What saving `request`'s season asks. */
class SourceSeason(private val center: SourceCenter, private val request: SourcesRequest) : SeasonHost {
    override val who: String? get() = center.host.profile
    override suspend fun sources(): List<ScoredStream> = SourceDesk(center).apply { run(request, partial = false) }.found.playable
    override suspend fun hasServices(): Boolean = !center.host.debrids.current().isEmpty
    override suspend fun fileName(pack: ParsedStream, episode: EpisodeHint): String? = center.host.debrids.current().link(pack, episode).link.filename

    /** The best that can really be saved: what a service holds has given its link. */
    override suspend fun bestSource(episode: Video): ScoredStream? {
        val ranked = SourceDesk(center).apply { run(SourcesRequest(request.title, episode.id, episode), partial = false, balanced = true) }.found.playable
        val desk = center.host.debrids.current()
        for (s in BestDownload.candidates(ranked) { SourceRoute.isHeld(it, desk.slugs) }) {
            if (TorrentSource.of(s.parsed.stream) == null) return s
            try { desk.link(s.parsed, EpisodeHint(episode.season, episode.episode)); return s } catch (_: DebridDesk.Refused) {}
        }
        return null
    }
}
