package app.harbor.core.titles

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import kotlin.math.roundToInt

/** What a poster may carry, as the profile's settings have it (cards-tab.tsx). */
data class CardRules(
    val status: Boolean = true,
    val award: Award = Award.badge,
    val tab: TabPlace = TabPlace.above,
    /** The Top 10 ribbon's side; null without one. */
    val ribbon: Side? = null,
    val bookmark: Corner? = Corner.topEnd,
    val watched: Boolean = true,
    val dub: Boolean = true,
    val onDisk: Boolean = true,
    val scores: List<CardScore.Source> = listOf(CardScore.Source.imdb),
    /** An anime's score is IMDb's rather than MyAnimeList's. */
    val animeByImdb: Boolean = false,
    val animeScore: Boolean = true,
    val scoresOnTop: Boolean = false,
    val most: Int = 3,
    val shrinks: Boolean = true,
    /** Cards without words say more than one score. */
    val bare: Boolean = false,
) {
    enum class Award { tabs, badge, none }
    enum class TabPlace { above, below, top }
    enum class Side { left, right }
    enum class Corner { topStart, topEnd, bottomStart, bottomEnd }

    /** Whether a score comes from one of the services asked for many titles at once. */
    val wantsMdbList: Boolean
        get() = scores.any { it in listOf(CardScore.Source.audience, CardScore.Source.metacritic, CardScore.Source.letterboxd, CardScore.Source.mdblist, CardScore.Source.trakt, CardScore.Source.simkl) }
    val wantsOmdb: Boolean get() = CardScore.Source.rt in scores

    companion object {
        private val shown = setOf("showImdbBadge", "showRtBadge", "showSimklBadge")

        /** A row of wide cards has its own set, `tvCardOptions`, laid over the shared one. */
        fun from(settings: JsonObject?, wide: Boolean = false): CardRules {
            val s: Map<String, JsonElement> = settings.orEmpty() + (if (wide) settings?.get("tvCardOptions").obj.orEmpty() else emptyMap())
            fun on(key: String, fallback: Boolean) = s[key].bool ?: fallback
            fun word(key: String) = (s[key] as? JsonPrimitive)?.takeIf { it.isString }?.content
            return CardRules(
                status = on("showCardBadges", true),
                award = Award.entries.firstOrNull { it.name == word("cardAwardDisplay") } ?: Award.badge,
                tab = TabPlace.entries.firstOrNull { it.name == word("awardTabPosition") } ?: TabPlace.above,
                ribbon = if (on("top10Ribbon", false)) Side.entries.firstOrNull { it.name == word("top10RibbonSide") } ?: Side.right else null,
                bookmark = word("watchlistBadge").let { w -> if (w == null) Corner.topEnd else Corner.entries.firstOrNull { it.name == w } },
                watched = on("showWatchedBadge", true),
                dub = on("showDubBadge", true),
                onDisk = on("showLocalLibraryBadge", true),
                scores = CardScore.Source.entries.filter { src -> src.field?.let { on(it, it in shown) } ?: false },
                animeByImdb = word("animeCardRating") == "imdb",
                animeScore = on("showMalBadge", true),
                scoresOnTop = word("badgePlacement") == "top",
                // A wide card has room for all of them.
                most = if (wide) 10 else (s["cardBadgeLimit"].int ?: 3).coerceIn(1, 10),
                shrinks = on("scaleScoreStack", true),
                bare = settings?.get("hidePosterTitles").bool ?: false,
            )
        }
    }
}

/** Something that is true of a title now (card-badges.ts). */
sealed interface CardStatus {
    data object New : CardStatus
    data object InCinema : CardStatus
    /** Back on screens, and the year it first was. */
    data class Rerun(val year: String?) : CardStatus

    companion object {
        /** A film out for more than nine months that is in cinemas again is a rerun. */
        fun of(type: String, releaseInfo: String?, released: String?, inCinema: Boolean, today: LocalDate): CardStatus? {
            if (type == "movie" && inCinema) {
                val day = released?.let { runCatching { LocalDate.parse(it.take(10)) }.getOrNull() }
                return if (day != null && ChronoUnit.DAYS.between(day, today) / 30.44 > 9) Rerun(releaseInfo) else InCinema
            }
            return if (releaseInfo == today.year.toString()) New else null
        }
    }
}

/** The one badge a poster carries of those it could (card-one-badge.ts). */
sealed interface CardBadge {
    data class Status(val status: CardStatus) : CardBadge
    data class Award(val award: CardAward) : CardBadge
    data object Dub : CardBadge

    companion object {
        fun one(status: CardStatus?, award: CardAward?, dub: Boolean, rules: CardRules): CardBadge? {
            if (rules.status && status != null) return Status(status)
            if (rules.award == CardRules.Award.badge && award != null) return Award(award)
            return if (rules.dub && dub) Dub else null
        }
    }
}

/** The prize named on a card (card-award.tsx). */
data class CardAward(val type: String, val wins: Int, /** "2 Oscars" */ val label: String) {
    companion object {
        private val nouns = mapOf(
            "oscar" to "Oscar", "emmy" to "Emmy", "golden_globe" to "Globe", "bafta" to "BAFTA", "bafta_tv" to "BAFTA", "sag" to "SAG", "critics_choice" to "Critics", "cannes" to "Cannes",
            "venice" to "Venice", "berlin" to "Berlin", "annie" to "Annie", "spirit" to "Spirit", "saturn" to "Saturn", "cesar" to "Cesar", "goya" to "Goya", "blue_dragon" to "Blue Dragon",
            "baeksang" to "Baeksang", "bifa" to "BIFA",
        )
        private val anime = mapOf("crunchyroll" to "Crunchyroll", "taaf" to "TAAF", "jmaf" to "JMAF", "r_anime" to "r/anime", "animation_kobe" to "Kobe")
        /** wikidata.ts `awardSummary`. */
        private val order = "oscar emmy bafta bafta_tv golden_globe sag cannes venice berlin critics_choice spirit annie saturn cesar goya blue_dragon baeksang bifa".split(" ")

        fun classic(type: String, wins: Int): CardAward {
            val noun = nouns[type] ?: "Award"
            return CardAward(type, wins, if (wins > 1) "$wins ${if (noun.endsWith("s")) noun else "${noun}s"}" else noun)
        }

        /** The most renowned prize it won. `entries` is by prize. */
        fun best(entries: Map<String, List<TitleAward.Entry>>): CardAward? =
            order.firstNotNullOfOrNull { t -> entries[t]?.count { it.won }?.takeIf { it > 0 }?.let { classic(t, it) } }

        fun bestAnime(won: List<TitleAward>): CardAward? {
            val first = won.firstOrNull { it.wins > 0 } ?: return null
            val n = first.wins
            val label = if (first.id == "crunchyroll") "$n ${if (n == 1) "Award" else "Awards"}" else anime[first.id] ?: first.shorthand
            return CardAward(first.id, n, label)
        }
    }
}

/** A score said under a poster (card-badge-caption.ts). */
data class CardScore(val source: Source, val value: Double) {
    /** In the order the first of them is taken (use-card-score-state.ts). */
    enum class Source(val field: String?) {
        mal(null), imdb("showImdbBadge"), tmdb("showTmdbBadge"), simkl("showSimklBadge"), rt("showRtBadge"), audience("showPopcornBadge"),
        metacritic("showMetacriticBadge"), letterboxd("showLetterboxdBadge"), mdblist("showMdblistBadge"), trakt("showTraktBadge"),
    }

    val caption: String
        get() = when (source) {
            Source.mal -> "MAL $number"
            Source.imdb -> "IMDb $number"
            Source.tmdb -> "TMDB $number"
            Source.simkl -> "Simkl $number"
            Source.rt -> "Rotten Tomatoes $number"
            Source.audience -> "Audience $number"
            Source.metacritic -> "Metacritic $number"
            Source.letterboxd -> "Letterboxd $number"
            Source.mdblist -> "MDBList $number"
            Source.trakt -> "Trakt $number"
        }

    /** The number alone, beside the service's mark. */
    val number: String
        get() = when (source) {
            Source.mal, Source.imdb, Source.tmdb -> oneDecimal(value)
            // Kept out of ten; shown out of five, as Letterboxd does.
            Source.letterboxd -> oneDecimal(value / 2)
            Source.rt, Source.audience, Source.trakt -> "${value.roundToInt()}%"
            Source.simkl, Source.metacritic, Source.mdblist -> "${value.roundToInt()}"
        }

    companion object {
        /** As many of those shown as the card may carry, the first of them first. */
        fun several(found: List<CardScore>, rules: CardRules, anime: Boolean): List<CardScore> =
            if (anime) listOfNotNull(first(found, rules, true))
            else rules.scores.mapNotNull { s -> found.firstOrNull { it.source == s } }.take(rules.most)

        /** How much smaller a row of `n` scores is drawn (card-score-stack.tsx). */
        fun shrink(n: Int): Double = if (n <= 3) 1.0 else if (n == 4) 0.88 else if (n == 5) 0.78 else 0.7

        /** The first there is of those shown. */
        fun first(found: List<CardScore>, rules: CardRules, anime: Boolean): CardScore? {
            if (anime) {
                if (!rules.animeScore) return null
                return (if (rules.animeByImdb) found.firstOrNull { it.source == Source.imdb } else null) ?: found.firstOrNull { it.source == Source.mal }
            }
            return rules.scores.firstNotNullOfOrNull { s -> found.firstOrNull { it.source == s } }
        }
    }
}

/** MDBList's scores of many titles in one request (mdblist-batch.ts). */
object MdbListScores {
    const val batch = 100

    suspend fun ask(ids: List<String>, movie: Boolean, key: String, send: Send = netSend): Map<String, List<CardScore>>? {
        val body = JsonObject(mapOf("ids" to JsonArray(ids.map(::JsonPrimitive))))
        val r = send(HttpAsk("POST", "https://api.mdblist.com/imdb/${if (movie) "movie" else "show"}/?apikey=${encoded(key)}", mapOf("Content-Type" to "application/json"), body.toString()))
        return r?.takeIf { it.ok }?.let { read(it.json) }
    }

    fun read(answer: JsonElement?): Map<String, List<CardScore>> {
        val out = mutableMapOf<String, List<CardScore>>()
        for (o in answer.list.mapNotNull { it.obj }) {
            val ids = o["ids"]
            val id = listOf(ids["imdb"], ids["imdbid"], o["imdbid"], o["imdb_id"]).mapNotNull { it.content }.firstOrNull { it.startsWith("tt") } ?: continue
            val rows = o.objects("ratings")
            fun rating(vararg names: String) = names.firstNotNullOfOrNull { n -> rows.firstOrNull { it["source"].text == n }?.get("value").num?.takeIf { it > 0 } }
            val found = mutableListOf<CardScore>()
            rating("simkl")?.let { found.add(CardScore(CardScore.Source.simkl, if (it > 10) it / 10 else it)) }
            rating("tomatoesaudience", "audience", "popcorn")?.let { found.add(CardScore(CardScore.Source.audience, it)) }
            rating("metacritic")?.let { found.add(CardScore(CardScore.Source.metacritic, it)) }
            rating("letterboxd")?.let { found.add(CardScore(CardScore.Source.letterboxd, it)) }
            rating("trakt")?.let { found.add(CardScore(CardScore.Source.trakt, it)) }
            listOf("score_average", "scoreaverage", "score").firstNotNullOfOrNull { k -> o[k].num?.takeIf { it > 0 } }?.let { found.add(CardScore(CardScore.Source.mdblist, it)) }
            out[id] = found
        }
        return out
    }
}

/** The anime with a dub that is out or coming (anime-dub-sub.ts), by MyAnimeList's and AniList's numbers. */
class DubList(answer: JsonElement?) {
    val mal: Set<Int> = answer.list.mapNotNull { it["idMal"].int }.toSet()
    val aniList: Set<Int> = answer.list.mapNotNull { it["id"].int }.toSet()

    fun has(mal: Int?, aniList: Int?): Boolean = (mal != null && mal in this.mal) || (aniList != null && aniList in this.aniList)

    companion object {
        const val address = "https://raw.githubusercontent.com/RockinChaos/AniSchedule/master/raw/v2/dub-schedule.json"
    }
}

/** How large and how round the profile wants its posters (poster-card-section.tsx). */
data class PosterShape(val scale: Double = 1.0, val radius: Double = 12.0) {
    companion object {
        fun from(settings: JsonObject?) = PosterShape(
            (settings?.get("posterScale").num ?: 1.0).coerceIn(0.8, 1.5),
            (settings?.get("posterRadius").num ?: 12.0).coerceIn(0.0, 40.0),
        )
        val sizes = listOf(0.8 to "Compact", 0.9 to "Dense", 1.0 to "Standard", 1.15 to "Balanced", 1.3 to "Comfort", 1.5 to "Large")
    }
}
