package app.harbor.core.downloads

import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.EpisodeFile
import app.harbor.core.streams.EpisodeHint
import app.harbor.core.streams.HDRFormat
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.Resolution
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.Source
import app.harbor.tv.Video

/** A whole season saved at once: from one torrent that holds it, or an episode at a time (download/season-pack.ts, season-download.ts). */
object SeasonPack {
    fun isPack(s: ParsedStream, season: Int?): Boolean =
        s.seasonPack && !s.stream.infoHash.isNullOrEmpty() && (season == null || s.season == null || s.season == season)

    /** The torrent alone: which file and how big it is differ by episode. */
    fun source(s: ParsedStream, file: Int? = null): ParsedStream = s.copy(
        size = null,
        stream = s.stream.copy(
            url = null, externalUrl = null, ytId = null, nzbUrl = null, fileIdx = file?.toDouble(), fileMustInclude = null,
            behaviorHints = s.stream.behaviorHints?.copy(filename = null, fileName = null, videoSize = null),
        ),
    )

    fun matches(filename: String?, v: Video): Boolean = filename == null || EpisodeFile.variantMatch(filename, v.season, v.episode)

    /** The episodes nothing is saved of yet, or on its way. */
    fun pending(episodes: List<Video>, title: String, items: List<DownloadItem>, there: (DownloadItem) -> Boolean = { true }): List<Video> =
        episodes.filter { v ->
            items.none { d ->
                d.titleId == title && d.season == v.season && d.episode == v.episode && d.status != DownloadItem.Status.error &&
                    d.status != DownloadItem.Status.canceled && (d.status != DownloadItem.Status.done || there(d))
            }
        }
}

data class SeasonResult(val total: Int = 0, val queued: Int = 0, val failed: Int = 0)

/** The source an episode is saved from where nobody picked one (auto-download.ts). No torrent engine here: only what a service holds or an addon links to. */
object BestDownload {
    private val sample = Regex("(?<![\\p{L}\\p{N}_])sample(?![\\p{L}\\p{N}_])", RegexOption.IGNORE_CASE)

    fun candidates(ranked: List<ScoredStream>, maxHeight: Int? = null, held: (ParsedStream) -> Boolean): List<ScoredStream> =
        ranked.filter { s ->
            val p = s.parsed
            val name = p.stream.behaviorHints?.filename ?: p.stream.behaviorHints?.fileName ?: ""
            (maxHeight == null || height(p.resolution) <= maxHeight) && !sample.containsMatchIn(name) && p.size.let { it == null || it >= 10 * 1024 * 1024 }
        }.sortedByDescending { it.score }.filter { held(it.parsed) || isFile(it.parsed) }.take(8)

    /** What an addon links to by itself, where that is a file. */
    fun isFile(s: ParsedStream): Boolean {
        val url = s.stream.url ?: return false
        if (!s.stream.infoHash.isNullOrEmpty()) return false
        val scheme = url.substringBefore("://", "").lowercase()
        return (scheme == "http" || scheme == "https") && !DownloadName.isInPieces(url)
    }

    private fun height(r: Resolution) = when (r) {
        Resolution.k4 -> 2160
        Resolution.p1080 -> 1080
        Resolution.p720 -> 720
        else -> 480
    }

    fun label(s: ParsedStream): String {
        val quality = listOfNotNull(s.resolution.text, s.hdrFormat?.text, if (s.source == Source.other) null else s.source.text).joinToString(" ")
        return if (quality.isEmpty()) s.stream.addonName else "$quality · ${s.stream.addonName}"
    }
}
