package app.harbor.core.picker

import app.harbor.core.streams.AddonRanking
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.AnimeCore
import app.harbor.core.streams.StreamEpisode
import app.harbor.core.streams.StreamIds

// What the addons are asked for a video, and what the answers are checked against (stream-ids.ts, addons.ts,
// episode-pipeline-input.ts).

private val animeIds = listOf("kitsu", "mal", "anidb", "anilist")
private fun isAnimeId(id: String): Boolean = animeIds.any(id::startsWith)

/** The ids a video goes by, and which of them each addon takes. */
data class SourceQuestion(
    val type: String,
    val ids: List<String>,
    /** The IMDb number of an anime's episode, where the profile wants addons asked with that one first. */
    val preferred: String? = null,
    /** The anime number is a guess: whoever also takes the IMDb one is asked with that. */
    val unverified: Boolean = false,
    /** The addon the title was listed by, as `Addon.origin` has it, and the id it knows the video by: it is always asked. */
    val origin: String? = null,
    val originId: String? = null,
) {
    /** One request: the type it is asked under, then those tried when that gives nothing. */
    internal data class Ask(val id: String, val types: List<String>)

    /** `asks` go out at once; the ids of `others` one after another, only when those gave nothing. */
    internal data class Plan(val asks: List<Ask>, val others: List<String> = emptyList())

    private fun sorted(): List<String> = ids.sortedBy { id ->
        if (id == preferred && id.startsWith("tt")) -1 else order.indexOfFirst(id::startsWith).takeIf { it >= 0 } ?: 999
    }

    /** Null: the addon has nothing for this, and isn't asked. */
    internal fun plan(addon: Addon): Plan? {
        if (!addon.givesStreams || AddonRanking.isSilent(addon.ranked)) return null
        fun others(id: String) = addon.streamTypes(id).filter { it != type }
        if (origin != null && originId != null && addon.origin == origin) return Plan(listOf(Ask(originId, listOf(type) + others(originId))))
        val sorted = sorted()
        val takes = sorted.filter { addon.serves("stream", type, it) }
        if (takes.isEmpty()) {
            // A type of its own, under which its lists give it.
            return sorted.firstNotNullOfOrNull { id -> addon.streamTypes(id).ifEmpty { null }?.let { Plan(listOf(Ask(id, it))) } }
        }
        val a = takes.firstOrNull(::isAnimeId)
        val tt = takes.firstOrNull { it.startsWith("tt") }
        val mine = when {
            a == null || tt == null -> listOf(takes.first())
            // Specials have no sure anime number, so they are asked for by both.
            special.matches(tt) -> if (tt == preferred) listOf(tt, a) else listOf(a, tt)
            else -> listOf(if (tt == preferred || unverified) tt else a)
        }
        return Plan(
            asks = mine.map { id -> Ask(id, listOf(type) + (if (known.any(id::startsWith)) emptyList() else others(id))) },
            others = if (ids.any(::isAnimeId)) emptyList() else takes - mine.toSet(),
        )
    }

    private companion object {
        val order = listOf("kitsu", "mal", "anidb", "anilist", "tt", "tmdb")
        val known = listOf("tt", "tmdb:", "kitsu:", "mal:", "anidb:", "anilist:", "tvdb:", "simkl:")
        val special = Regex("tt[0-9]+:0:[0-9]+")
    }
}

/** Everything a video is asked for and checked by, once its details are known. */
data class AskedFacts(
    val question: SourceQuestion,
    /** As the checks count the episode: where the title's IMDb page has it. */
    val season: Int? = null,
    val episode: Int? = null,
    val isAnime: Boolean = false,
    internal val absolute: Double? = null,
    internal val aliases: List<Double>? = null,
    internal val coordinates: List<Pair<Double, Double>>? = null,
    internal val splitPart: Int? = null,
    val released: String? = null,
    val runtime: Double? = null,
    /** The names it also goes by. */
    val titles: List<String>? = null,
    /** Only its own addon knows it: there is nothing to check the sources against. */
    val native: Boolean = false,
    /** The id of the addon that listed it, whose sources go first. */
    val originId: String? = null,
    /** Sources that came with its details: no addon is asked then. */
    val embedded: List<AddonStream> = emptyList(),
    /** The release group of the episode before. */
    val group: String? = null,
) {
    companion object {
        /**
         * `entry`: the anime entry the episode was found in, "kitsu:1:3". `origin`: the addon that listed the title, as
         * `Addon.origin` has it. `native`: see `isAddonOwn`.
         */
        fun of(
            id: String, type: String, episode: StreamEpisode?, imdb: String?, verified: Boolean, entry: String? = null, defaultVideo: String? = null,
            prefersImdb: Boolean = true, native: Boolean = false, origin: String? = null,
        ): AskedFacts {
            val e = episode
            val built = StreamIds.build(id, e, imdb, defaultVideo)
            val ids = if (entry != null) listOf(entry) + (built - entry) else built
            val guess = StreamIds.unverifiedAnimeSeasonId(id, e)
            val question = SourceQuestion(
                type = if (native) type else if (e != null || type == "series") "series" else "movie", ids = ids,
                preferred = if (prefersImdb && !native) StreamIds.preferredAnimeImdbStreamId(id, e, imdb, verified, ids) else null,
                unverified = guess != null && guess in ids && ids.first() != guess && ids.none { it != guess && SourceHistory.isAnimeListing(it) },
                origin = origin, originId = StreamIds.catalogEpisodeStreamId(id, e, ids),
            )
            val isAnime = ids.any { it.startsWith("kitsu:") || it.startsWith("mal:") }
            val split = AnimeCore.splitStreamCoordinates(e?.kitsuStreamId ?: ids.firstOrNull { it.startsWith("kitsu:") })
            val aligned = !isAnime || e?.imdbEpisode == null || e.episode == e.imdbEpisode
            val at = split?.coordinates?.get(0)
            val season = at?.first?.toInt() ?: (if (aligned) e?.imdbSeason else null) ?: e?.season
            val number = at?.second?.toInt() ?: (if (aligned) e?.imdbEpisode else null) ?: e?.episode
            return AskedFacts(
                question, season, number, isAnime,
                absolute = if (isAnime) ids.firstNotNullOfOrNull(AnimeCore::absoluteFromScopedId) else null,
                // A cour of a split show counts from 1, and its files often as the show does: both are right.
                aliases = split?.absoluteNumbers ?: if (isAnime && !aligned) e?.imdbEpisode?.let { listOf(it.toDouble()) } else null,
                coordinates = split?.coordinates ?: if (isAnime && season != null && number != null) listOf(season.toDouble() to number.toDouble()) else null,
                splitPart = at?.first?.toInt(), native = native,
            )
        }

        private val imdb = Regex("^tt[0-9]")

        /** The title is known to its own addon only. */
        fun isAddonOwn(id: String, type: String, origin: String?): Boolean =
            type == "tv" || type == "channel" ||
                (origin != null && !imdb.containsMatchIn(id) && listOf("tmdb:", "kitsu:", "mal:").none(id::startsWith))
    }
}

data class SeasonEpisode(val season: Int, val episode: Int)

/** A video of a title's details that brought its sources along. */
data class EmbeddedVideo(val id: String, val season: Int?, val episode: Int?, val streams: List<AddonStream>)

/** The sources a title's details hold for the video: by its id, else by its place, else those of the title itself. */
fun embedded(videos: List<EmbeddedVideo>, titleId: String, videoId: String?, at: SeasonEpisode?, addon: Addon?): List<AddonStream> {
    val pick = videoId?.let { v -> videos.firstOrNull { it.id == v } }
        ?: if (at != null) videos.firstOrNull { it.season == at.season && it.episode == at.episode } else videos.firstOrNull { it.id == titleId } ?: videos.singleOrNull()
    return pick?.streams.orEmpty().mapIndexed { i, s ->
        s.copy(addonId = addon?.let { it.id.ifEmpty { it.base } } ?: "embedded", addonName = addon?.name ?: "Addon", addonUrl = addon?.base, addonReturnIdx = i.toDouble())
    }
}
