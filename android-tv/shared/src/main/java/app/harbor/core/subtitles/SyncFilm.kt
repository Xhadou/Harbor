package app.harbor.core.subtitles

import app.harbor.tv.Meta

/** The film subtitles are looked for: by its ids and numbers, and by its file (SyncPlayer.swift). */
data class SyncFilm(
    val url: String,
    val title: Meta,
    val videoId: String,
    val season: Int? = null,
    val episode: Int? = null,
    val minutes: Double? = null,
    val headers: Map<String, String> = emptyMap(),
    val infoHash: String? = null,
    val file: Int? = null,
    val addon: String? = null,
    /** The file's name, or what the source list calls it. */
    val release: String? = null,
    val size: Long? = null,
    /** OpenSubtitles' hash of the file, where the add-on gave it. */
    val hash: String? = null,
    /** How subtitle sites count an anime's episode, once that was looked up. */
    val numbers: AnimeNumbers? = null,
) {
    private val anime get() = ANIME.any { videoId.startsWith("$it:") }

    /** Its number as subtitles count; an anime's own numbering is another. */
    val countedSeason: Int? get() = if (anime) numbers?.season else season
    val countedEpisode: Int? get() = if (anime) numbers?.episode else episode
    val tags: ReleaseTags get() = ReleaseTags(release ?: "", countedSeason, countedEpisode)

    /** This film or episode from this source. */
    val key: String get() = "${title.id}|${season ?: -1}|${episode ?: -1}|$url"
    val memoryKey: String get() = SubtitleMemory.media(title.id, season, episode)
    val streamKey: String? get() = SubtitleMemory.stream(infoHash, file, addon, title = release, size = size)

    /** The address can hold a way in. */
    override fun toString() = "SyncFilm($videoId)"

    /** What the providers and add-ons are asked. */
    fun query(langs: List<String>): SubtitleQuery {
        val all = (listOf(title.id) + listOfNotNull(title.imdb_id)).filter { it.isNotEmpty() }
        val tmdb = all.firstOrNull { it.startsWith("tmdb:") }?.substringAfterLast(':')
        val n = numbers
        val imdb = n?.imdb ?: all.firstOrNull { it.startsWith("tt") } ?: videoId.takeIf { it.startsWith("tt") }?.substringBefore(':')
        // An add-on that only knows IMDb's ids is asked by those.
        val also = if (n?.imdb != null && n.season != null && n.episode != null) listOf("${n.imdb}:${n.season}:${n.episode}") else emptyList()
        return SubtitleQuery(
            type = if (title.type == "movie") "movie" else "series", imdb = imdb, tmdb = tmdb, id = videoId.ifEmpty { null }, ids = also, title = title.name,
            year = title.releaseInfo?.take(4)?.toIntOrNull(), season = if (n?.episode == null) season else n.season, episode = n?.episode ?: episode,
            langs = langs, hash = hash, size = size, file = release,
        )
    }

    private companion object {
        val ANIME = listOf("kitsu", "mal", "anilist", "anidb")
    }
}
