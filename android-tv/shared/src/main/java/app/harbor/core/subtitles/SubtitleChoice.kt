package app.harbor.core.subtitles

/** An online subtitle in the player's list, with how well it fits the film. */
data class RankedSubtitle(
    val subtitle: OnlineSubtitle,
    /** 0 to 100; null where neither says anything of its release. */
    val percent: Int?,
    /** Sure enough to be offered as a better match. */
    val sure: Boolean,
) {
    val id: String get() = subtitle.url
}

object SubtitleChoice {
    /** The player's list: the wanted languages first, then by fit (best-match.ts, fetch-into-player.ts). */
    fun ranked(all: List<OnlineSubtitle>, langs: List<String>, film: ReleaseTags): List<RankedSubtitle> {
        class Entry(val r: RankedSubtitle, val lang: Int, val order: SubtitleOrder.Fit)
        return all.distinctBy { it.url }.map { s ->
            val own = film.fit(s.release ?: "")
            val order = SubtitleOrder.Fit(s, film)
            var percent = if (s.exactFile == true) 100 else own.percent
            // Another resolution says nothing of the timing, but the release isn't proven the same.
            val a = film.resolution
            val b = ReleaseTags(s.release ?: "").resolution
            if (s.exactFile != true && a != null && b != null && a != b) percent = percent?.let { minOf(it, 74) }
            Entry(RankedSubtitle(s, percent, order.confidence >= 4 && order.score > 0), SubLang.score(s.lang, langs), order)
        }.sortedWith(
            compareByDescending<Entry> { it.lang }.thenByDescending { it.order.confidence }.thenByDescending { it.order.rank }.thenByDescending { it.order.score },
        ).map { it.r }
    }

    /** How surely one fits: 5 for the very file, 4 for its release, less for a guess. */
    fun sureness(s: OnlineSubtitle, film: ReleaseTags): Int = SubtitleOrder.Fit(s, film).confidence

    /**
     * Those the player may start with by itself, best first (candidate-ranking.ts). An add-on's offer to translate is
     * an action and not a file: only the viewer starts one.
     */
    fun automatic(all: List<OnlineSubtitle>, langs: List<String>, film: ReleaseTags, season: Int? = null, episode: Int? = null): List<OnlineSubtitle> {
        class Entry(val s: OnlineSubtitle, val keys: DoubleArray, val name: String)
        fun n(b: Boolean?) = if (b == true) 1.0 else 0.0
        fun other(a: Double?, b: Int?) = a != null && b != null && a != b.toDouble()
        fun same(a: Double?, b: Int?) = a != null && b != null && a == b.toDouble()
        return all.mapNotNull { s ->
            val lang = SubLang.score(s.lang, langs)
            if (SubLang.isOffer(s.lang) || !(langs.isEmpty() || lang >= 0) || s.forced == true || s.foreignOnly == true ||
                other(s.season, season) || other(s.episode, episode)
            ) return@mapNotNull null
            val fit = SubtitleOrder.Fit(s, film)
            val sure = s.match?.sure
            val level = s.match?.level ?: 0.0
            if (fit.confidence <= 0) return@mapNotNull null
            val strong = when (sure) { OnlineSubtitle.Match.Sure.exact -> 2.0; OnlineSubtitle.Match.Sure.high -> 1.0; else -> 0.0 }
            val numbers = n(same(s.season, season)) + 2 * n(same(s.episode, episode)) + 2 * n(s.episodeConfirmed)
            val weak = when (sure) { OnlineSubtitle.Match.Sure.medium -> 3.0; OnlineSubtitle.Match.Sure.low -> 2.0; OnlineSubtitle.Match.Sure.unknown -> 1.0; else -> 0.0 }
            Entry(
                s,
                doubleArrayOf(
                    n(s.exactFile), lang.toDouble(), strong, if (strong > 0) level else 0.0, numbers, fit.confidence.toDouble(), fit.rank.toDouble(), fit.score.toDouble(), weak, level,
                    -n(s.machineTranslated), n(s.fromTrusted), s.rating?.score ?: 0.0, s.rating?.total ?: 0.0, s.downloads ?: 0.0,
                ),
                listOf(s.source.name, s.id, SubLang.normalize(s.lang), s.url, s.release ?: "", s.rawFilename ?: "").joinToString("|").lowercase(),
            )
        }.sortedWith { a, b ->
            a.keys.indices.firstOrNull { a.keys[it] != b.keys[it] }?.let { if (a.keys[it] > b.keys[it]) -1 else 1 } ?: a.name.compareTo(b.name)
        }.map { it.s }
    }
}
