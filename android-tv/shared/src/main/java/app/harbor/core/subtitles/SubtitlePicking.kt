package app.harbor.core.subtitles

/** Which subtitle the player takes by itself (PlayerSubtitles.swift, TrackChoice.swift). */
object SubtitlePicking {
    /** What shows now: its language, and whether it was loaded from outside the film. */
    data class Now(val lang: String?, val external: Boolean)

    /**
     * Whether one found online is to stand in for the subtitle that shows: for a language wanted more, or for one
     * surely made for this release. `sure` is how well the found one fits.
     */
    fun replaces(found: String, sure: Int, now: Now?, langs: List<String>, ownFirst: Boolean): Boolean {
        if (now == null) return true
        val a = SubLang.score(found, langs)
        val b = SubLang.score(now.lang ?: "", langs)
        if (a != b) return a > b
        // The film's own is taken to fit.
        return !now.external && !ownFirst && sure > 3
    }

    /**
     * The few to fetch and try. `automatic` is the finder's, best first; `had` is the sureness of one picked before,
     * whose place another takes only where it surely fits better.
     */
    fun candidates(automatic: List<OnlineSubtitle>, sureness: (OnlineSubtitle) -> Int, now: Now?, had: Int, langs: List<String>, ownFirst: Boolean): List<OnlineSubtitle> =
        automatic.filter { s ->
            val sure = sureness(s)
            replaces(s.lang, sure, now, langs, ownFirst) ||
                (now?.external == true && sure > maxOf(had, 3) && SubLang.score(s.lang, langs) == SubLang.score(now.lang ?: "", langs))
        }.take(SubtitlePreflight.MOST)

    /**
     * Which of the fetched ones shows, by their lines alone: the film's sound isn't listened to on the phone.
     * `duration` in seconds; null where none may show.
     */
    fun pick(cues: List<List<SubCue>>, duration: Double): Int? = SubtitlePreflight.pick(cues.map { SubtitlePreflight.timing(null, it, duration) })

    /** How far lines may be moved, in seconds. */
    fun delay(to: Double): Double = to.coerceIn(-600.0, 600.0)
}
