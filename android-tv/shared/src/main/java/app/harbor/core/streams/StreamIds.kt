package app.harbor.core.streams

/** An episode as the app plays it: where the viewer's catalog numbers it, and where other providers do. */
data class StreamEpisode(
    val season: Int,
    val episode: Int,
    val imdbId: String? = null,
    val imdbSeason: Int? = null,
    val imdbEpisode: Int? = null,
    val kitsuStreamId: String? = null,
    val videoId: String? = null,
)

/** The identifiers streams are asked for under, which differ by addon and by what the title is. */
object StreamIds {
    private val animeScheme = Rx("""^(kitsu|mal|anilist|anidb):""")
    private val imdbIdRx = Rx("""^tt\d+$""")
    private val bareTmdb = Rx("""^tmdb:(movie|tv):""")

    fun hasAnimeStreamIds(ids: List<String>): Boolean = ids.any(animeScheme::test)

    fun preferredAnimeImdbStreamId(
        metaId: String, episode: StreamEpisode?, imdbId: String?, imdbIdVerified: Boolean, streamIds: List<String>,
    ): String? {
        if (!hasAnimeStreamIds(streamIds)) return null
        val verifiedId = if (imdbIdRx.test(metaId)) metaId else if (imdbIdVerified) imdbId else null
        val id = episode?.imdbId ?: verifiedId
        if (id == null || !imdbIdRx.test(id)) return null
        var candidate = id
        if (episode != null) {
            val s = episode.imdbSeason ?: return null
            val e = episode.imdbEpisode ?: return null
            if (s < 0 || e < 1) return null
            candidate = "$id:$s:$e"
        }
        return candidate.takeIf { it in streamIds }
    }

    /** `kitsu:1234:5`, with the entry a scoped id names and the episode asked for. */
    private fun entryEpisode(metaId: String, episode: Int): String = metaId.split(":").let { "${it[0]}:${it[1]}:$episode" }

    fun unverifiedAnimeSeasonId(metaId: String, episode: StreamEpisode?): String? {
        if (episode == null || episode.kitsuStreamId != null || !animeScheme.test(metaId)) return null
        return if ((episode.imdbSeason ?: 0) >= 2) entryEpisode(metaId, episode.episode) else null
    }

    /** A catalog's own addon has to be asked with the episode's coordinates, not the series id. */
    fun catalogEpisodeStreamId(metaId: String, episode: StreamEpisode?, streamIds: List<String>): String {
        if (episode == null) return metaId
        return episode.videoId?.takeIf { it.isNotEmpty() && it in streamIds } ?: "$metaId:${episode.season}:${episode.episode}"
    }

    fun build(metaId: String, episode: StreamEpisode?, imdbId: String?, defaultVideoId: String? = null): List<String> {
        val out = LinkedHashSet<String>()
        fun push(s: String?) {
            if (!s.isNullOrEmpty()) out += s
        }

        push(if (episode != null) episode.videoId else defaultVideoId)

        val animeMeta = animeScheme.test(metaId) || episode?.kitsuStreamId != null
        val mappedSeason = episode?.imdbSeason
        val mappedEpisode = episode?.imdbEpisode
        // The provider's own coordinates for this episode, where the show has an IMDb id.
        val mappedImdb = (if (mappedSeason != null && mappedEpisode != null) episode.imdbId ?: imdbId else null)?.takeIf { it.startsWith("tt") }
        val mapped = mappedImdb?.let { "$it:$mappedSeason:$mappedEpisode" }
        if (!animeMeta) push(mapped)

        val unverified = unverifiedAnimeSeasonId(metaId, episode)
        when {
            !episode?.kitsuStreamId.isNullOrEmpty() -> push(episode?.kitsuStreamId)
            episode == null -> {
                // Some addons use the bare `tmdb:{id}` form and answer nothing to the scoped one.
                push(bareTmdb.replaceFirst(metaId, "tmdb:"))
                push(metaId)
            }
            animeScheme.test(metaId) -> if (mappedSeason != 0 && unverified == null) push(entryEpisode(metaId, episode.episode))
            metaId.startsWith("tt") || metaId.startsWith("tmdb:") -> if (!animeMeta) {
                push("${bareTmdb.replaceFirst(metaId, "tmdb:")}:${episode.season}:${episode.episode}")
                push("$metaId:${episode.season}:${episode.episode}")
            }
            else -> push("$metaId:${episode.season}:${episode.episode}")
        }

        if (imdbId != null && imdbId.startsWith("tt")) {
            if (episode == null) push(imdbId) else if (!animeMeta) push("$imdbId:${episode.season}:${episode.episode}")
        }

        // The provider's number may differ from the entry's own, so it is asked last.
        if (animeMeta && mapped != null && mappedSeason != null && mappedEpisode != null && episode != null) {
            val sameSeason = mappedSeason >= 2 && episode.season == mappedSeason && episode.kitsuStreamId == null
            if (episode.episode < mappedEpisode || mappedSeason == 0 || sameSeason || (mappedSeason >= 1 && mappedEpisode >= 1)) push(mapped)
        }
        push(unverified)

        // That provider's numbering belongs to the base show, so it stays an alias and is never asked.
        if (AnimeCore.splitStreamCoordinates(episode?.kitsuStreamId) != null) return out.filter { !it.startsWith("tt") && !it.startsWith("tmdb:") }
        return out.toList()
    }
}
