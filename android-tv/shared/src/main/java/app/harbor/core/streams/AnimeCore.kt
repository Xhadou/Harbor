package app.harbor.core.streams

/** The parts of the anime identity rules that need no network: telling which episode a source is for. */
object AnimeCore {
    private val normalizer = Rx("[^a-z0-9]+")
    private fun normalize(value: String): String = normalizer.replaceAll(JS.lowercased(value), " ")

    private val entryParts = listOf(
        """\bphantom blood\b""", """\bbattle tendency\b""", """\bstardust crusaders\b""",
        """\b(?:diamond is unbreakable|diamond wa kudakenai)\b""", """\b(?:golden wind|ougon no kaze|vento aureo)\b""",
        """\bstone ocean\b""", """\bsteel ball run\b""",
    ).map { Rx(it) }

    /** Which parts of the franchise the titles asked for name. */
    private fun wantedParts(expected: List<String>?): Set<Rx> {
        val wanted = expected.orEmpty().map(::normalize)
        return entryParts.filterTo(mutableSetOf()) { part -> wanted.any(part::test) }
    }

    private val splitPartNames = mapOf(
        2 to Rx("""\b(?:the separation|ketsubetsu tan)\b"""),
        3 to Rx("""\b(?:the conflict|soukoku tan)\b"""),
        4 to Rx("""\b(?:the calamity|kashin tan)\b"""),
    )

    private fun matchesSplitPart(text: String, part: Int): Boolean {
        val normalized = normalize(text)
        return splitPartNames[part]?.test(normalized) == true || Rx.of("""\b(?:part|cour|season)\s*$part\b""").test(normalized)
    }

    /**
     * Splits sources around the episode asked for, into those kept and those dropped. Only those with a concrete
     * token for another episode are dropped; packs, batches and names without an episode pass, since they may hold
     * the one wanted. `valid` can hold an entry-relative number and a provider alias, so either numbering is kept.
     */
    fun partitionByExactEpisode(
        streams: List<ParsedStream>, valid: Set<Double>, coordinates: List<Pair<Double, Double>>? = null, splitPart: Int? = null,
        entryTitles: List<String>? = null,
    ): Pair<List<ParsedStream>, List<ParsedStream>> {
        val wantedParts = wantedParts(entryTitles)
        return streams.partition { s ->
            val season = s.season?.toDouble()
            val episode = s.episode?.toDouble()
            val text by lazy(LazyThreadSafetyMode.NONE) { "${s.hintedFilename ?: ""} ${s.title ?: ""} ${s.description ?: ""}" }
            val wrongEntry = wantedParts.isNotEmpty() && normalize(text).let { actual -> entryParts.any { it !in wantedParts && it.test(actual) } }
            val ambiguousRelative = splitPart != null && splitPart > 1 && season == null && episode != null &&
                coordinates?.firstOrNull()?.second == episode && !matchesSplitPart(text, splitPart)
            val wrongSeason = season != null && coordinates != null && coordinates.none { it.first == season && (episode == null || it.second == episode) }
            val wrongEpisode = !s.seasonPack && episode != null && episode !in valid
            !(wrongEntry || ambiguousRelative || wrongSeason || wrongEpisode)
        }
    }

    private val scopedId = Rx("""^(?:kitsu|mal):\d+:(\d+)$""")

    fun absoluteFromScopedId(id: String?): Double? = scopedId.firstMatch(id ?: "")?.get(1)?.toDouble()

    private val splitPartSeason = mapOf(43078.0 to 1, 46903.0 to 2, 48015.0 to 3, 49444.0 to 4)
    private val kitsuScoped = Rx("""^kitsu:(\d+):(\d+)$""")

    fun splitFranchiseDisplaySeason(kitsuId: Double?): Int? = splitPartSeason[kitsuId]

    data class SplitCoordinates(val coordinates: List<Pair<Double, Double>>, val absoluteNumbers: List<Double>)

    /** TYBW's cour, TYBW-continuous and whole-Bleach numbers are distinct spaces. */
    fun splitStreamCoordinates(streamId: String?): SplitCoordinates? {
        val m = kitsuScoped.firstMatch(streamId ?: "") ?: return null
        val season = splitFranchiseDisplaySeason(m[1]!!.toDouble()) ?: return null
        val episode = m[2]!!.toDouble()
        if (episode < 1) return null
        val tybw = listOf(0, 13, 26, 40)[season - 1] + episode
        return SplitCoordinates(listOf(season.toDouble() to episode, 17.0 to tybw), listOf(tybw, 366 + tybw))
    }

    /** Provider coordinate pairs to try, the IMDb-aligned one first. */
    fun coordPairs(season: Double?, episode: Double?, imdbSeason: Double?, imdbEpisode: Double?): List<Pair<Double, Double>> {
        fun pair(s: Double?, e: Double?): Pair<Double, Double>? =
            if (s != null && e != null && s.isFinite() && e.isFinite() && s >= 1 && e >= 1) s to e else null
        return listOfNotNull(pair(imdbSeason, imdbEpisode), pair(season, episode)).distinct()
    }
}
