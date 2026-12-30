package app.harbor.core.browse

/** Movies' rows for the hour and the season (feed/moods.ts): "Tonight · Neo-Noir". */
data class Mood(val id: String, val title: String, val params: Map<String, String>) {
    companion object {
        private const val POPULAR = "popularity.desc"
        private const val RATED = "vote_average.desc"

        private fun mood(
            id: String, title: String, genres: List<Int>, score: String, votes: Int, by: String, more: Map<String, String> = emptyMap(),
        ): Mood {
            val p = mutableMapOf("vote_average.gte" to score, "vote_count.gte" to votes.toString(), "sort_by" to by)
            if (genres.isNotEmpty()) p["with_genres"] = genres.joinToString(",")
            p.putAll(more)
            return Mood(id, title, p)
        }

        private val pool = listOf(
            mood("comfort", "Comfort Watch", listOf(10751, 35, 16), "7.2", 1200, POPULAR),
            mood("mind-benders", "Mind Benders", listOf(878, 9648, 53), "7.4", 1500, RATED),
            mood("after-dark", "After Dark", listOf(27), "6.6", 400, POPULAR),
            mood("date-night", "Date Night", listOf(10749, 35), "7.0", 700, RATED),
            mood("adrenaline", "Adrenaline Rush", listOf(28, 53), "6.9", 1200, POPULAR),
            mood("tearjerker", "Bring the Tissues", listOf(18, 10749), "7.6", 1200, RATED),
            mood("feel-good", "Feel-Good Hits", listOf(35, 10751), "7.0", 1000, POPULAR),
            mood("laugh", "Laugh Out Loud", listOf(35), "6.8", 1200, POPULAR),
            mood("heist", "Heists & Cons", listOf(80, 53), "7.0", 800, RATED),
            mood("space", "Into the Stars", listOf(878), "7.0", 1500, RATED),
            mood("fantasy", "Sword & Sorcery", listOf(14, 12), "7.0", 1200, POPULAR),
            mood("true-crime", "True Crime Files", listOf(80, 99), "7.2", 150, RATED),
            mood("slow-burn", "Slow-Burn Dramas", listOf(18), "7.7", 1500, RATED),
            mood("neo-noir", "Neo-Noir", listOf(80, 9648), "7.3", 700, RATED),
            mood("coming-of-age", "Coming of Age", listOf(18, 35), "7.3", 600, RATED),
            mood("epic-adventure", "Epic Adventures", listOf(12, 28), "7.2", 1500, POPULAR),
            mood("war-stories", "War Stories", listOf(10752, 18), "7.4", 800, RATED),
            mood("westerns", "Saddle Up", listOf(37), "7.0", 300, RATED),
            mood("animation-night", "Animation Night", listOf(16), "7.4", 800, RATED),
            mood("musicals", "Turn It Up", listOf(10402), "7.0", 200, RATED),
            mood("history-buff", "History Buff", listOf(36, 18), "7.4", 600, RATED),
            mood("mystery-box", "Whodunit", listOf(9648, 53), "7.2", 800, RATED),
            mood("visually-stunning", "Eye Candy", listOf(12, 14, 878), "7.3", 2000, POPULAR),
            mood("cult-classics", "Cult Classics", emptyList(), "7.5", 600, "vote_count.desc", mapOf("primary_release_date.lte" to "2005-12-31")),
        )

        private val sessions = listOf(
            "This Morning" to listOf("feel-good", "comfort", "laugh", "animation-night", "coming-of-age"),
            "This Afternoon" to listOf("epic-adventure", "fantasy", "space", "westerns", "history-buff"),
            "Tonight" to listOf("date-night", "neo-noir", "heist", "slow-burn", "mystery-box", "visually-stunning"),
            "Late Night" to listOf("after-dark", "mind-benders", "true-crime", "adrenaline", "war-stories"),
        )

        /** The season's own row, and the mood it stands in for. Months count from 1. */
        private fun seasonal(year: Int, m: Int, d: Int): Pair<Mood, String> = when {
            m == 12 && d >= 27 || m == 1 && d <= 4 -> mood("new-year", "New Year, New Stories", listOf(35, 12), "7.0", 1500, POPULAR) to "feel-good"
            m == 2 && d <= 15 -> mood("valentine", "Be My Valentine", listOf(10749), "7.0", 800, RATED) to "date-night"
            m == 10 -> mood("spooky", "Spooky Season", listOf(27), "6.4", 300, POPULAR) to "after-dark"
            m == 12 -> mood("holiday", "Holiday Warmth", listOf(10751, 35), "6.8", 600, POPULAR) to "comfort"
            m in 6..8 -> mood("summer", "Summer Blockbusters", listOf(28, 12, 878), "6.8", 3000, POPULAR) to "epic-adventure"
            m == 1 || m == 2 || m == 3 && d <= 20 ->
                mood("awards", "Awards Contenders", emptyList(), "7.3", 800, RATED, mapOf("primary_release_date.gte" to "${year - 2}-01-01")) to "slow-burn"
            m == 9 || m == 11 -> mood("autumn", "Cozy Autumn Nights", listOf(18, 9648), "7.4", 800, RATED) to "slow-burn"
            else -> mood("spring", "Spring Awakening", listOf(35, 12, 10751), "7.0", 800, POPULAR) to "feel-good"
        }

        private fun <T> turned(list: List<T>, n: Int): List<T> = (n % list.size).let { list.drop(it) + list.take(it) }

        fun rows(clock: BrowseClock, count: Int = 6): List<Mood> {
            val w = clock.wall()
            val session = when { w.hour < 11 -> 0; w.hour < 17 -> 1; w.hour < 22 -> 2; else -> 3 }
            val seed = clock.dailySeed
            val (season, instead) = seasonal(w.year, w.month, w.day)
            val out = mutableListOf(season.copy(id = "mood-" + season.id))
            val used = hashSetOf(season.id, instead)
            val (label, first) = sessions[session]
            for (id in turned(first, seed) + turned(pool.map { it.id }, seed + session * 31)) {
                if (out.size >= count) break
                val m = pool.firstOrNull { it.id == id } ?: continue
                if (used.add(id)) out.add(Mood("mood-" + m.id, "$label · ${m.title}", m.params))
            }
            return out
        }
    }
}
