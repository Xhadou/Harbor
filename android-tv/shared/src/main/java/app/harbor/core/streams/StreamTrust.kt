package app.harbor.core.streams

import kotlin.math.abs

enum class MediaKind { movie, series }

/** What the viewer asked for, which the sources are held against. */
data class TrustOptions(
    val kind: MediaKind? = null,
    val expectedTitle: String? = null,
    val expectedYear: Int? = null,
    val expectedSeason: Int? = null,
    val expectedEpisode: Int? = null,
    val releaseDate: String? = null,
    val allowSeasonPacks: Boolean? = null,
    val allowCam: Boolean? = null,
    val strict: Boolean? = null,
    val disabled: Boolean? = null,
    val isAnime: Boolean? = null,
    val expectedTitles: List<String>? = null,
)

data class TrustResult(val keep: List<ParsedStream>, val rejected: List<Rejection>)

/** Throws out the sources that cannot be what was asked for: stubs, fakes, trailers, another film or episode. */
object StreamTrust {
    private val blacklist = listOf(".exe", ".zip", ".rar", ".lnk", ".scr", ".bat", ".iso", ".img")
    private val trailer = Rx(
        """(?<![A-Za-z0-9])(?:trailer|teaser|tlr|trl|tra(?:iler)?|sneak[\s.\-_]?peek|preview|behind[\s.\-_]?the[\s.\-_]?scenes|featurette|making[\s.\-_]?of|deleted[\s.\-_]?scene|bloopers?|gag[\s.\-_]?reel|extras?|promo)(?![A-Za-z0-9])""",
        "i",
    )
    private val placeholderBanner = Rx(
        """(?:\u{1F6AB}|\u26A0\uFE0F?|\u2757|\u2139\uFE0F?)\s*(?:no\s+streams?\s+(?:found|available)|streams?\s+filtered|streams?\s+blocked|filtered)""",
        "iu",
    )
    private val statusLine = Rx("""\b(?:expires?\s+in|days?\s+left|premium\s+(?:active|expir(?:ed|ing))|api\s+limit|quota\s+used)\b""", "i")
    private val videoExtension = Rx("""\.(mkv|mp4|m4v|avi|webm|mov|ts)(?:\?|$)""", "i")
    private val fakeStudio = Rx("""(?:^|[^a-z0-9])(?:dragon[\s._-]?money|telesynch)(?:$|[^a-z0-9])""", "i")
    private val shortFormat = Rx(
        """\b(short|shorts|mini|mini[\s.\-_]?episode|ova|special|specials|skit|sketch|chibi|micro|webisode|vignette|interlude)\b""",
        "i",
    )
    private val fakeGroups = setOf("LAMA", "DJT", "TELLY", "RUDE", "TELESYNC", "TELESYNCH", "DRAGONMONEY")
    private const val mib = 1_048_576.0
    private const val tinyStubFloor = 5 * mib
    private const val dayMs = 86_400_000.0

    /** The least a file can weigh and still be what it says, in MiB: in cinemas, usually, and for older titles. */
    private class Floor(val cinema: Double, val normal: Double, val older: Double)

    private val movieMinSize = mapOf(
        Resolution.k4 to Floor(2560.0, 1536.0, 600.0),
        // 1.2 GiB is not a whole number of bytes, and is rounded to one.
        Resolution.p1080 to Floor(JS.round(1.2 * 1024 * mib) / mib, 700.0, 250.0),
        Resolution.p720 to Floor(600.0, 400.0, 120.0),
        Resolution.p480 to Floor(250.0, 150.0, 50.0),
        Resolution.sd to Floor(200.0, 100.0, 25.0),
    )
    private val episodeMinSize = mapOf(
        Resolution.k4 to Floor(1024.0, 600.0, 200.0),
        Resolution.p1080 to Floor(400.0, 250.0, 100.0),
        Resolution.p720 to Floor(200.0, 120.0, 40.0),
        Resolution.p480 to Floor(80.0, 50.0, 12.0),
        Resolution.sd to Floor(50.0, 30.0, 8.0),
    )
    private val animeEpisodeMinSize = mapOf(
        Resolution.k4 to Floor(600.0, 400.0, 150.0),
        Resolution.p1080 to Floor(220.0, 150.0, 50.0),
        Resolution.p720 to Floor(100.0, 60.0, 20.0),
        Resolution.p480 to Floor(40.0, 28.0, 8.0),
        Resolution.sd to Floor(25.0, 18.0, 5.0),
    )

    fun apply(streams: List<ParsedStream>, opts: TrustOptions = TrustOptions(), clock: StreamClock): TrustResult {
        if (opts.disabled == true) return TrustResult(streams, emptyList())
        val keep = mutableListOf<ParsedStream>()
        val rejected = mutableListOf<Rejection>()
        val check = Check(opts, clock)
        for (s in streams) {
            val reason = check.reason(s)
            if (reason != null) rejected += Rejection(s, reason) else keep += s
        }
        return TrustResult(keep, rejected)
    }

    private fun isShortFormat(s: ParsedStream): Boolean = shortFormat.test("${s.hintedFilename ?: ""} ${s.title ?: ""} ${s.name ?: ""}")

    private class Check(private val opts: TrustOptions, private val clock: StreamClock) {
        private val movie = opts.kind == MediaKind.movie
        private val series = opts.kind == MediaKind.series
        private val anime = opts.isAnime == true
        private val strict = opts.strict ?: true
        private val cinema = isInCinemaWindow(opts.releaseDate, clock)
        private val older = isOlderCatalog(opts.releaseDate, opts.expectedYear, clock)
        private val titles: List<Title> =
            if (opts.expectedTitle.isNullOrEmpty()) emptyList() else (listOf(opts.expectedTitle) + opts.expectedTitles.orEmpty()).map(::Title)
        private val animeTitles = if (series && anime) opts.expectedTitles.orEmpty().map(::Title) else emptyList()

        private fun tooSmall(table: Map<Resolution, Floor>, s: ParsedStream): Boolean {
            val f = table.getValue(s.resolution)
            return s.size != null && s.size < (if (older) f.older else if (cinema) f.cinema else f.normal) * mib
        }

        private fun namesAnotherTitle(s: ParsedStream): Boolean {
            if (titles.isEmpty() || s.parsedTitle.isEmpty()) return false
            val parsed = Title(s.parsedTitle)
            return titles.none { titleMatches(it, parsed, s.year, opts.expectedYear, clock) }
        }

        fun reason(s: ParsedStream): String? {
            val st = s.stream
            if (st.url.isNullOrEmpty() && st.infoHash.isNullOrEmpty() && st.ytId.isNullOrEmpty() && st.externalUrl.isNullOrEmpty() && st.nzbUrl.isNullOrEmpty()) {
                return "no-playable-source"
            }
            val said = Hay("${st.title ?: ""} ${st.name ?: ""} ${st.description ?: ""}")
            if (!said.ascii && placeholderBanner.test(said)) return "addon-placeholder-banner"
            if (st.infoHash.isNullOrEmpty() && !(st.url != null && videoExtension.test(st.url)) && !JS.truthy(st.behaviorHints?.videoSize) &&
                st.behaviorHints?.filename.isNullOrEmpty() && statusLine.test(said)
            ) {
                return "addon-status-card"
            }

            val filename = JS.lowercased(st.hintedFilename ?: "")
            val haystack = Hay(JS.lowercased("${st.hintedFilename ?: ""} ${st.title ?: ""} ${st.name ?: ""}"))
            blacklist.firstOrNull(filename::endsWith)?.let { return "suspicious-extension:$it" }
            if (trailer.test(haystack)) return "trailer-or-extra"
            if (s.releaseGroupNormalized in fakeGroups || fakeStudio.test(haystack)) return "known-fake-group"
            if (s.size != null && s.size < tinyStubFloor) return "size-stub"

            if (movie && tooSmall(movieMinSize, s)) return "movie-stub-too-small-for-${s.resolution.text}"
            if (movie && s.size != null && cinema && !s.source.isTheaterCapture) {
                val sizeMB = s.size / mib
                if (sizeMB < 250) return "new-release-virus-${JS.string(JS.round(sizeMB))}mb"
                if (sizeMB < 500 && !isShortFormat(s)) return "new-release-stub-${JS.string(JS.round(sizeMB))}mb"
            }
            if (movie && !anime && (s.seasonPack || s.season != null || s.episode != null)) return "series-result-for-movie"
            if (strict && movie && !anime && cinema && opts.expectedYear != null && s.year == null && s.source == Source.other && s.resolution == Resolution.sd) {
                return "cinema-bare-untagged"
            }
            if (strict && movie && namesAnotherTitle(s)) return "title-mismatch"
            if (strict && movie && cinema && opts.expectedYear != null && s.year != null && s.year != opts.expectedYear) {
                return "cinema-year-mismatch:${s.year}-vs-${opts.expectedYear}"
            }
            if (strict && movie) {
                val sequel = titles.firstOrNull()?.sequel ?: 0
                if (sequel >= 2 && !hasSequelToken("${st.hintedFilename ?: ""} ${st.title ?: ""}", sequel)) return "filename-missing-sequel"
            }
            if (strict && movie && cinema) {
                if (s.source == Source.bluRay || s.remux) return "fresh-cinema-fake-bluray"
                val web = s.source == Source.webDL || s.source == Source.webRip || s.source == Source.bdRip || s.source == Source.hdRip
                if (s.resolution == Resolution.k4 && web) return "fresh-cinema-fake-4k-web"
                if ((s.resolution == Resolution.p1080 || s.resolution == Resolution.p720) && web) return "fresh-cinema-fake-web"
                if (s.source == Source.hdtv && (s.resolution == Resolution.k4 || s.resolution == Resolution.p1080)) return "fresh-cinema-fake-hdtv"
            }

            if (series && tooSmall(if (anime) animeEpisodeMinSize else episodeMinSize, s) && !isShortFormat(s)) {
                return "episode-stub-too-small-for-${s.resolution.text}"
            }
            if (strict && series && !anime && namesAnotherTitle(s)) return "title-mismatch"
            if (strict && animeTitles.isNotEmpty() && s.parsedTitle.isNotEmpty()) {
                val parsed = Title(s.parsedTitle)
                if (animeTitles.none { titleTokensPresent(it, parsed) }) return "anime-title-mismatch"
            }

            // A native library row's fileIdx is Harbor's own guess, so its filename is still checked.
            val hasFileIdx = st.fileIdx != null && !st.addonId.endsWith("-library")
            if (strict && !anime && !hasFileIdx) {
                val wantedSeason = opts.expectedSeason
                val wanted = opts.expectedEpisode
                if (s.seasonPack) {
                    if (series && wanted != null && opts.allowSeasonPacks != true) return "season-pack-not-episode"
                } else {
                    if (wantedSeason != null && s.season != null && s.season != wantedSeason) return "season-mismatch:${s.season}-vs-$wantedSeason"
                    if (wanted != null && s.episode != null) {
                        val inSpan = s.season == (wantedSeason ?: s.season ?: 0) && wanted in s.episode..(s.episodeEnd ?: s.episode)
                        if (!inSpan) return "episode-mismatch:${s.episode}-vs-$wanted"
                    }
                }
            }
            return if (s.scamScore >= 5 && opts.allowCam != true && !older) "scam-score-${s.scamScore}" else null
        }
    }

    // Titles

    private val romanToNumber = mapOf("ii" to 2, "iii" to 3, "iv" to 4, "v" to 5, "vi" to 6, "vii" to 7, "viii" to 8, "ix" to 9, "x" to 10)
    private val numberToRoman = romanToNumber.entries.associate { (roman, n) -> n to roman }
    private val numberToWord =
        mapOf(2 to "two", 3 to "three", 4 to "four", 5 to "five", 6 to "six", 7 to "seven", 8 to "eight", 9 to "nine", 10 to "ten")
    private val stopwords = setOf(
        "the", "a", "an", "of", "and", "in", "to", "for", "on", "at", "by", "is", "or", "as", "from", "with", "into", "movie", "film",
    )

    private val alnumTokens = Rx("""[a-z0-9]+""", "i")

    private fun hasSequelToken(text: String, sequel: Int): Boolean =
        alnumTokens.allMatches(JS.lowercased(text)).any { it[0].let { t -> t == sequel.toString() || t == numberToRoman[sequel] || t == numberToWord[sequel] } }

    private val numberNameTail = Rx("""(?:\bno\.?|\bnr\.?|\bnumber|#|n\u00B0|\u2116)\s*(?:\d{1,2}|[ivx]+)\s*$""", "i")
    private val yearInParens = Rx("""\(\d{4}\)""")
    private val partWords = Rx("""\b(part|chapter|vol|volume)\b""", "i")
    private val trailingNumber = Rx("""(?:\s|^)(\d{1,2}|[ivx]+)\s*$""", "i")

    internal fun sequelMarker(title: String): Int? {
        val trimmed = JS.trim(partWords.replaceAll(yearInParens.replaceAll(title, ""), ""))
        // No text without a number or a Roman one at its end names a sequel.
        if (trimmed.isEmpty() || trimmed.last() !in "0123456789ivxIVX") return null
        if (numberNameTail.test(trimmed)) return null
        val token = JS.lowercased(trailingNumber.firstMatch(trimmed)?.get(1) ?: return null)
        return if (token[0] in '0'..'9') token.toInt().takeIf { it in 2..20 } else romanToNumber[token]
    }

    private val combiningMarks = Rx("""[\u0300-\u036F]""")
    private val letterRuns = Rx("""[\p{L}\p{N}]+""", "u")

    private fun tokenize(text: String): List<String> =
        letterRuns.allMatches(combiningMarks.replaceAll(JS.normalizedNFKD(JS.lowercased(text)), "")).mapNotNull { m ->
            if (m.end - m.start < 3) null else m[0]?.takeIf { it !in stopwords }
        }

    /** A title with what is compared of it, read once however many sources it is held against. */
    private class Title(text: String) {
        val sequel: Int? = sequelMarker(text)
        val tokens: List<String> = tokenize(text)
        val lookup: Set<String> = tokens.toSet()
    }

    private fun countOverlap(words: List<String>, lookup: Set<String>): Int = words.count { w ->
        w in lookup || (w.length >= 4 && lookup.any { it.length >= 4 && (w.startsWith(it) || it.startsWith(w)) })
    }

    fun titleMatches(expected: String, parsed: String, parsedYear: Int?, expectedYear: Int?, clock: StreamClock): Boolean =
        titleMatches(Title(expected), Title(parsed), parsedYear, expectedYear, clock)

    private fun titleMatches(expected: Title, parsed: Title, parsedYear: Int?, expectedYear: Int?, clock: StreamClock): Boolean {
        val e = expected.sequel
        val p = parsed.sequel
        if (e != null && p != null && p != e) return false
        // Only one of the two names a number: the year has to say they are the same film.
        if ((e == null) != (p == null)) {
            if (parsedYear == null || expectedYear == null || abs(parsedYear - expectedYear) > yearTolerance(expectedYear, clock)) return false
        }
        // A one- or two-word title that a longer name merely contains is not that title.
        if (expected.tokens.size in 1..2 && parsed.tokens.size - countOverlap(expected.tokens, parsed.lookup) > 2) return false
        return titleTokensPresent(expected, parsed)
    }

    fun titleTokensPresent(expected: String, parsed: String): Boolean = titleTokensPresent(Title(expected), Title(parsed))

    private fun titleTokensPresent(expected: Title, parsed: Title): Boolean {
        if (expected.tokens.isEmpty() || parsed.tokens.isEmpty()) return true
        val overlap = countOverlap(expected.tokens, parsed.lookup)
        return overlap >= 2 || overlap * 2 >= expected.tokens.size || countOverlap(parsed.tokens, expected.lookup) * 2 >= parsed.tokens.size
    }

    private fun yearTolerance(expectedYear: Int, clock: StreamClock): Int {
        val age = clock.year - expectedYear
        return if (age >= 30) 4 else if (age >= 15) 3 else if (age >= 5) 2 else 1
    }

    private fun daysSince(releaseDate: String?, clock: StreamClock): Double? {
        if (releaseDate.isNullOrEmpty()) return null
        return (clock.nowMilliseconds - (clock.parse(releaseDate) ?: return null)) / dayMs
    }

    private fun isInCinemaWindow(releaseDate: String?, clock: StreamClock): Boolean {
        val days = daysSince(releaseDate, clock) ?: return false
        return days > -90 && days < 60
    }

    private fun isOlderCatalog(releaseDate: String?, expectedYear: Int?, clock: StreamClock): Boolean {
        daysSince(releaseDate, clock)?.let { return it > 365 * 2 }
        return expectedYear != null && clock.year - expectedYear > 2
    }
}
