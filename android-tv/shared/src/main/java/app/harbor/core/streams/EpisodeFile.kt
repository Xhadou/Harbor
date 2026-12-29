package app.harbor.core.streams

/** Which file of a torrent or a debrid listing is the episode asked for. */
data class EpisodeHint(val season: Int?, val episode: Int?)

sealed interface EpisodeFilePick<out T> {
    data class File<T>(val file: T) : EpisodeFilePick<T>
    data class Failure(val reason: EpisodeFileFailure) : EpisodeFilePick<Nothing>
}

enum class EpisodeFileFailure(val text: String) { noVideoFile("no-video-file"), episodeUnconfirmed("episode-unconfirmed") }

class EpisodeFileFields<T>(val name: (T) -> String, val size: (T) -> Double, val isVideo: (String) -> Boolean)

object EpisodeFile {
    private val videoExt = Rx("""\.(mkv|mp4|avi|mov|m4v|webm|ts|flv|wmv|m2ts|mpg|mpeg|ogv|3gp)(\?|#|$)""", "i")
    private val seasonDir = Rx("""^(?:season|s)[ ._-]*0*(\d{1,3})$""", "i")
    private val bareEpisode = Rx("""^(?:e|ep|episode)?[ ._-]*0*(\d{1,4})(?=$|[ ._-])""", "i")
    private val extension = Rx("""\.[a-z0-9]{2,4}$""", "i")

    private fun pathSegments(name: String): List<String> = name.split('\\', '/').filter { it.isNotEmpty() }
    private fun baseName(name: String): String = pathSegments(name).lastOrNull() ?: name

    /** A bare `03.mkv` or `E03.mkv` names an episode only directly inside a `Season 2` or `S02` folder. */
    fun span(name: String): EpisodeSpan? {
        val segments = pathSegments(name)
        val base = segments.lastOrNull() ?: name
        EpisodeSpan.parse(base)?.let { return it }
        val bare = bareEpisode.firstMatch(extension.replaceFirst(base, "")) ?: return null
        val folder = seasonDir.firstMatch(JS.trim(segments.dropLast(1).lastOrNull() ?: "")) ?: return null
        val season = folder[1]!!.toInt()
        val episode = bare[1]!!.toInt()
        return if (season > 0 && episode > 0) EpisodeSpan(season, episode, episode) else null
    }

    internal fun fileRegex(season: Int, episode: Int): Rx = Rx.of(
        """s0*$season[^0-9]?e0*$episode(?![0-9])|(?<![A-Za-z0-9])${pad2(season)}${pad2(episode)}(?![0-9])|\b${season}x0*$episode(?![0-9])""", "i",
    )

    fun variantMatch(text: String, season: Int?, episode: Int): Boolean {
        if (season != null) {
            EpisodeSpan.parse(text)?.let { return it.contains(season, episode) }
            if (fileRegex(season, episode).test(text)) return true
            if (Rx.of("""season\s*0*$season\s*(?:episode|ep|e)\s*0*$episode(?![0-9])""", "i").test(text)) return true
            if (!Rx.of("""(?:^|[^a-z0-9])(?:s0*$season|season\s*0*$season)(?![0-9])""", "i").test(text)) return false
        }
        return Rx.of("""(?:^|[^a-z0-9])e0*$episode(?![0-9])""", "i").test(text)
    }

    fun matchIndex(names: List<String>, hint: EpisodeHint?): Int {
        val season = hint?.season ?: return -1
        val episode = hint.episode ?: return -1
        val re = fileRegex(season, episode)
        return names.indexOfFirst { name -> videoExt.test(name) && (span(name)?.contains(season, episode) ?: re.test(baseName(name))) }
    }

    private fun namesOtherEpisode(name: String, season: Int, episode: Int): Boolean = span(name)?.contains(season, episode) == false

    fun <T> pick(files: List<T>, fileIdx: Int?, hint: EpisodeHint?, fields: EpisodeFileFields<T>): EpisodeFilePick<T> {
        if (files.isEmpty()) return EpisodeFilePick.Failure(EpisodeFileFailure.noVideoFile)
        val season = hint?.season
        val episode = hint?.episode
        val indexed = fileIdx?.let(files::getOrNull)
        if (indexed != null) {
            val name = fields.name(indexed)
            if (season == null || episode == null || (fields.isVideo(name) && matchIndex(listOf(name), hint) == 0)) return EpisodeFilePick.File(indexed)
        }
        val videos = files.filter { fields.isVideo(fields.name(it)) }
        val pool = videos.ifEmpty { files }
        pool.getOrNull(matchIndex(pool.map(fields.name), hint))?.let { return EpisodeFilePick.File(it) }
        if (season == null || episode == null) return EpisodeFilePick.File(pool.maxBy(fields.size))

        // Absolute-numbered and single-episode releases name no season, so a lone or indexed video naming no
        // other episode still counts.
        fun plausible(f: T): Boolean = fields.name(f).let { fields.isVideo(it) && !namesOtherEpisode(it, season, episode) }
        if (indexed != null && plausible(indexed)) return EpisodeFilePick.File(indexed)
        if (videos.size == 1 && plausible(videos[0])) return EpisodeFilePick.File(videos[0])
        return EpisodeFilePick.Failure(EpisodeFileFailure.episodeUnconfirmed)
    }

    /**
     * Addons sometimes send one file index for every episode of a season pack. When the file at `chosen` is
     * named as another episode and another file names the one asked for, that file is used.
     */
    fun correctedIndex(names: List<String>, chosen: Int, hint: EpisodeHint?): Int {
        val season = hint?.season ?: return chosen
        val episode = hint.episode ?: return chosen
        val span = span(names.getOrNull(chosen) ?: "") ?: return chosen
        if (span.contains(season, episode)) return chosen
        return matchIndex(names, hint).takeIf { it >= 0 } ?: chosen
    }
}
