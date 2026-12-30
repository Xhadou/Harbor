package app.harbor.core.browse

import app.harbor.core.data.AnimeCategory
import app.harbor.core.data.Award
import app.harbor.core.data.AwardBucket
import app.harbor.core.data.BundledLists
import app.harbor.core.data.CuratedList
import app.harbor.tv.Anime
import app.harbor.tv.Meta
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.JsonObject
import java.lang.ref.SoftReference
import java.text.Normalizer

/** What a title won and was up for, of one prize (awards-block.tsx). */
data class TitleAward(val prize: Award, val entries: List<Entry>) {
    data class Entry(val category: String?, val year: Int?, val won: Boolean, val people: List<String>)

    val id: String get() = prize.type
    val wins: Int get() = entries.count { it.won }
    val nominations: Int get() = entries.count { !it.won }

    /** Those with a category, newest first. */
    fun listed(won: Boolean): List<Entry> = entries.filter { it.won == won && it.category != null }.sortedByDescending { it.year ?: 0 }

    /** "2020", "2019–2021" */
    val years: String?
        get() {
            val all = entries.mapNotNull { it.year }
            val first = all.minOrNull() ?: return null
            val last = all.max()
            return if (first == last) "$first" else "$first–$last"
        }
}

/** Who won in a category, year by year. */
data class AwardHistory(val category: Award.Category, val winners: List<Winner>) {
    data class Work(val title: String, val imdb: String?)
    data class Winner(
        val id: Int, val year: Int, val work: String, val recipients: List<String>, val imdb: String?, val nominees: List<Work>,
    )

    val id: String get() = category.key

    /** award-list.tsx: whether its titles are shows. */
    val isSeries: Boolean get() = Awards.namesSeries(category.name)

    /** Whether an anime ceremony gives it to a film. */
    val isFilm: Boolean get() = Regex("Film|Movie|Theatrical").containsMatchIn(category.name)

    companion object {
        /**
         * award-list.tsx: those of a decade, or with the words in the title or a name.
         * anime-award.tsx: those of a year, or with the words in the title or, with [naming], the category.
         */
        fun filtered(all: List<AwardHistory>, decade: Int? = null, year: Int? = null, text: String, naming: Boolean = false): List<AwardHistory> {
            val q = text.trim().lowercase()
            return all.mapNotNull { g ->
                val named = naming && q in g.category.name.lowercase()
                val winners = g.winners.filter { w ->
                    if (decade != null && w.year !in decade until decade + 10) false
                    else if (year != null && w.year != year) false
                    else q.isEmpty() || named || q in w.work.lowercase() || w.recipients.any { q in it.lowercase() }
                }
                if (winners.isEmpty()) null else g.copy(winners = winners)
            }
        }
    }
}

/** Someone who won it, before TMDB is asked who they are. */
data class AwardWinner(val name: String, val role: Role, val work: String, val year: Int, val wins: Int) {
    enum class Role { actor, director, writer }
}

/** What a person won and was put up for, of one prize. */
data class PersonAward(val award: Award, val entries: List<Entry>) {
    data class Entry(val category: String, val year: Int, val won: Boolean, val work: String?, val imdb: String?)

    val wins: Int get() = entries.count { it.won }
    val nominations: Int get() = entries.count { !it.won }
    val id: String get() = award.type
}

/** The history of eighteen prizes (awards-history.ts, award-page.ts), from a file of four megabytes. */
class Awards(private val lists: BundledLists) {
    private var data = SoftReference<Map<String, Map<String, AwardBucket>>>(null)

    /** An anime's prizes by the name of its franchise. */
    @Volatile private var anime: Map<String, List<Pair<Award, TitleAward.Entry>>>? = null

    /** The best win of each franchise: grand, year, prestige. */
    @Volatile private var bests: Map<String, Triple<Int, Int, Int>> = emptyMap()

    /** Read once though a row of tiles asks at the same time: the file is four megabytes. */
    private val reading = Mutex()

    private suspend fun all(): Map<String, Map<String, AwardBucket>> =
        data.get() ?: reading.withLock { data.get() ?: lists.awardHistory().also { data = SoftReference(it) } }

    private suspend fun buckets(award: Award): Map<String, AwardBucket> {
        val file = award.file ?: return all()[award.type].orEmpty()
        val ids = lists.animeAwardIds()
        return lists.animeWinners(file).mapValues { (_, c: AnimeCategory) ->
            AwardBucket(c.name, c.winners.sortedByDescending { it.year }.map { AwardBucket.Entry(year = it.year, title = it.title, imdb = ids[plain(it.title)]) })
        }
    }

    suspend fun catalogue(): List<Award> = lists.awards()

    /** The prizes the app's own file has for a title: by its name, within a year of when it came out. */
    suspend fun bundled(title: String, year: Int?): Map<String, List<TitleAward.Entry>> {
        val want = plain(title)
        if (want.isEmpty()) return emptyMap()
        val out = LinkedHashMap<String, List<TitleAward.Entry>>()
        for ((prize, buckets) in all()) {
            val found = buckets.toSortedMap().values.flatMap { b ->
                b.entries.filter { e ->
                    val t = e.title ?: return@filter false
                    (year == null || Math.abs(e.year - year) <= 1) && plain(t) == want
                }.map { TitleAward.Entry(b.name, it.year, it.won != false, it.recipients.orEmpty()) }
            }
            if (found.isNotEmpty()) out[prize] = found
        }
        return out
    }

    /** What an anime won, by any of its names; nothing where it came out after all of those prizes. */
    suspend fun ofAnime(names: List<String>, year: Int?): List<TitleAward> {
        val prizes = readAnime()
        val won = names.map { franchise(it) }.filter { it.isNotEmpty() }.distinct().flatMap { k ->
            val found = anime?.get(k).orEmpty()
            if (year == null || found.any { (it.second.year ?: 0) >= year - 1 }) found else emptyList()
        }
        return prizes.mapNotNull { p ->
            val mine = won.filter { it.first.type == p.type }.map { it.second }
            if (mine.isEmpty()) null else TitleAward(p, mine)
        }
    }

    /** Every ceremony's winners by franchise, read once. */
    private suspend fun readAnime(): List<Award> {
        val prizes = lists.animeAwards()
        if (anime != null) return prizes
        val by = HashMap<String, MutableList<Pair<Award, TitleAward.Entry>>>()
        val best = HashMap<String, Triple<Int, Int, Int>>()
        val order = compareBy<Triple<Int, Int, Int>>({ it.first }, { it.second }, { it.third })
        prizes.forEachIndexed { i, p ->
            val buckets = buckets(p)
            val grand = grandest[p.type].orEmpty()
            for (c in p.categories) {
                for (e in buckets[c.key]?.entries.orEmpty()) {
                    val t = e.title ?: continue
                    val f = franchise(t)
                    val win = Triple(if (c.key in grand) 1 else 0, e.year, -i)
                    by.getOrPut(f) { mutableListOf() }.add(p to TitleAward.Entry(c.name, e.year, true, listOf(t)))
                    val had = best[f]
                    if (had == null || order.compare(had, win) < 0) best[f] = win
                }
            }
        }
        bests = best
        anime = by
        return prizes
    }

    /** Those of a list that won something, each show once, by the year of its best win. */
    suspend fun winners(among: List<Meta>): List<Meta> {
        readAnime()
        val had = HashSet<String>()
        return among.mapNotNull { m ->
            val f = franchise(m.name)
            val win = bests[f]
            if (win == null || !had.add(f)) null else m.copy(name = withoutNumber(animeFranchiseName(m.name))) to win.second
        }.sortedByDescending { it.second }.map { it.first }
    }

    /** awards-history.ts `readAwardHistory`. */
    suspend fun history(award: Award): List<AwardHistory> {
        val buckets = buckets(award)
        return award.categories.mapNotNull { c ->
            val raw = buckets[c.key]?.entries ?: return@mapNotNull null
            val nominees = HashMap<Int, MutableList<AwardHistory.Work>>()
            for (e in raw) {
                val t = e.title
                if (e.won == false && !t.isNullOrEmpty()) nominees.getOrPut(e.year) { mutableListOf() }.add(AwardHistory.Work(t, e.imdb))
            }
            val winners = raw.mapIndexedNotNull { i, e ->
                val names = e.recipients.orEmpty()
                val work = e.title ?: names.firstOrNull()
                if (e.won == false || work.isNullOrEmpty()) null
                else AwardHistory.Winner(i, e.year, work, names, e.imdb, nominees[e.year].orEmpty())
            }
            if (winners.isEmpty()) null else AwardHistory(c, winners)
        }
    }

    /** The titles that won its main prizes or were up for them, newest first, and the people who won most. */
    suspend fun summary(award: Award): Pair<List<Meta>, List<AwardWinner>> {
        class Film(val title: String, val year: Int, val series: Boolean, val imdb: String?)
        val films = LinkedHashMap<String, Film>()
        val people = HashMap<AwardWinner.Role, LinkedHashMap<String, AwardWinner>>()
        fun add(title: String, year: Int, series: Boolean, imdb: String?) {
            if (title.isEmpty()) return
            val k = plain(title)
            val had = films[k]
            if (had == null || (had.imdb == null && imdb != null) || ((had.imdb != null) == (imdb != null) && year > had.year)) {
                films[k] = Film(title, year, series, imdb ?: had?.imdb)
            }
        }
        for (g in history(award)) {
            if (g.category.key in award.filmKeys) {
                val series = isSeries(g.category.name)
                for (w in g.winners) {
                    add(w.work, w.year, series, w.imdb)
                    for (n in w.nominees) add(n.title, w.year, series, n.imdb)
                }
            } else {
                val role = role(g.category.name) ?: continue
                for (w in g.winners) {
                    for (name in w.recipients.flatMap { names(it) }) {
                        val k = plain(name)
                        if (k.isEmpty()) continue
                        val of = people.getOrPut(role) { LinkedHashMap() }
                        val had = of[k]
                        of[k] = when {
                            had == null -> AwardWinner(name, role, w.work, w.year, 1)
                            w.year > had.year -> had.copy(wins = had.wins + 1, year = w.year, work = w.work)
                            else -> had.copy(wins = had.wins + 1)
                        }
                    }
                }
            }
        }
        val shown = films.values.filter { it.imdb?.startsWith("tt") == true }.sortedByDescending { it.year }.take(800).map { f ->
            val id = f.imdb!!
            Meta(
                id = id, type = if (f.series) "series" else "movie", name = f.title, poster = "https://images.metahub.space/poster/small/$id/img",
                background = CuratedList.backdrop(id), releaseInfo = f.year.toString(),
            )
        }
        val most = listOf(AwardWinner.Role.actor to 18, AwardWinner.Role.director to 14, AwardWinner.Role.writer to 14)
        return shown to most.flatMap { (role, n) ->
            people[role]?.values?.toList().orEmpty().sortedWith(compareByDescending<AwardWinner> { it.wins }.thenByDescending { it.year }).take(n)
        }
    }

    /** Everything a person won or was up for, by prize, the one with most wins first. */
    suspend fun of(person: String): List<PersonAward> {
        val want = plain(person)
        if (want.isEmpty()) return emptyList()
        val data = all()
        return lists.awards().mapNotNull { award ->
            val best = LinkedHashMap<String, PersonAward.Entry>()
            for (bucket in data[award.type].orEmpty().toSortedMap().values) {
                for (e in bucket.entries) {
                    if (e.recipients.orEmpty().none { it.length >= want.length - 4 && plain(it) == want }) continue
                    val entry = PersonAward.Entry(bucket.name, e.year, e.won != false, e.title, e.imdb)
                    val key = "${plain(e.title ?: person)}|${categoryKey(bucket.name)}|${e.year}"
                    val had = best[key]
                    if (had == null || (entry.won && !had.won)) best[key] = entry
                }
            }
            if (best.isEmpty()) null else PersonAward(award, best.values.sortedByDescending { it.year })
        }.sortedWith(compareByDescending<PersonAward> { it.wins }.thenByDescending { it.nominations })
    }

    /** What each of these people won a prize for, by the work's [key]: of its prizes the most renowned. */
    suspend fun won(by: List<String>): Map<String, Map<String, Award>> {
        val wanted = HashMap<String, String>()
        for (n in by) wanted.putIfAbsent(plain(n), n)
        val exact = by.toSet()
        val data = all()
        val out = HashMap<String, HashMap<String, Award>>()
        for (award in lists.awards()) {
            for (bucket in data[award.type].orEmpty().values) {
                for (e in bucket.entries) {
                    val work = e.title ?: continue
                    val who = e.recipients ?: continue
                    if (e.won == false) continue
                    for (r in who) {
                        // Only a name with marks on its letters can be another's spelling of it.
                        val name = (if (r in exact) r else if (r.any { it.code > 127 }) wanted[plain(r)] else null) ?: continue
                        out.getOrPut(name) { HashMap() }.putIfAbsent(plain(work), award)
                    }
                }
            }
        }
        return out
    }

    companion object {
        /** Each ceremony's prize for the anime of the year. The ceremonies come in the order of their weight. */
        private val grandest: Map<String, Set<String>> = mapOf(
            "crunchyroll" to setOf("anime_of_the_year"), "taaf" to setOf("anime_of_the_year"), "jmaf" to setOf("grand_prize"),
            "r_anime" to setOf("anime_of_the_year"), "animation_kobe" to setOf("best_film", "best_tv"),
        )

        /** As [won] keeps the works. */
        fun key(work: String): String = plain(work)

        private val marks = Regex("\\p{M}+")

        /** The letters and digits alone: one list writes "Journey's" and another "Journey’s". */
        private fun franchise(name: String): String =
            Normalizer.normalize(Anime.franchiseKey(withoutNumber(animeFranchiseName(name))), Normalizer.Form.NFD)
                .replace(marks, "").filter { it.isLetterOrDigit() }

        /** "Haikyu!! 2" is Haikyu!!, but "Kaiju No. 8" is called that. */
        fun withoutNumber(name: String): String {
            val m = Regex("(^|\\s)(\\d{1,2})$").find(name) ?: return name
            if (m.groupValues[2].toInt() !in 2..20) return name
            val head = name.substring(0, m.range.first).replace(Regex("[\\s:.\\-]+$"), "")
            val counted = Regex("\\b(?:No|Vol|Ver|Chapter|Part|Cour|Ep|Episode)\\.?$", RegexOption.IGNORE_CASE)
            return if (head.any { it in 'a'..'z' || it in 'A'..'Z' } && !counted.containsMatchIn(head)) head else name
        }

        /** Letters and numbers only, without accents. */
        fun plain(s: String): String {
            val out = StringBuilder()
            var gap = false
            for (u in Normalizer.normalize(s, Normalizer.Form.NFKD).lowercase()) {
                if (Character.getType(u) == Character.NON_SPACING_MARK.toInt()) continue
                if (u in 'a'..'z' || u in '0'..'9') {
                    if (gap && out.isNotEmpty()) out.append(' ')
                    gap = false
                    out.append(u)
                } else {
                    gap = true
                }
            }
            return out.toString()
        }

        fun role(category: String): AwardWinner.Role? {
            val n = category.lowercase()
            if ("actor" in n || "actress" in n || "performance" in n) return AwardWinner.Role.actor
            if ("director" in n || "directing" in n) return AwardWinner.Role.director
            return if ("screenplay" in n || Regex("\\bwrit").containsMatchIn(n)) AwardWinner.Role.writer else null
        }

        fun isSeries(name: String): Boolean = Regex("\\bseries\\b|television|\\btv\\b").containsMatchIn(name.lowercase())

        fun namesSeries(name: String): Boolean =
            Regex("series|television|\\btv\\b|daytime|talk|host|reality|variety|game show|soap|anthology").containsMatchIn(name.lowercase())

        /** "Joel Coen & Ethan Coen" is two people; a network or "the novel" is nobody. */
        fun names(raw: String): List<String> =
            raw.split(Regex("\\s*&\\s*|\\s+[aA][nN][dD]\\s+|\\s*,\\s*")).map { it.trim() }.filter { name ->
                val k = plain(name)
                k.isNotEmpty() && k !in nobody && !Regex("\\bbrothers\\b").containsMatchIn(name.lowercase())
            }

        private val nobody = setOf(
            "various", "various artists", "abc", "cbs", "nbc", "fx", "hbo", "hbo max", "max", "showtime", "amazon", "amazon prime video", "netflix",
            "hulu", "usa", "amc", "apple tv", "the novel", "the play", "the memoir", "the book", "the novella", "the short story",
            "the television play", "the story", "a story", "novel", "p r", "p n",
        )

        private val small = setOf(
            "outstanding", "performance", "by", "a", "an", "the", "in", "of", "for", "role", "award", "awards", "best", "achievement", "motion",
            "picture", "television", "tv", "miniseries", "series", "mini", "and", "or", "at", "as", "to",
        )

        /** The same category under its names over the years. */
        fun categoryKey(s: String): String = plain(s).split(' ').filter { it.isNotEmpty() && it !in small }.joinToString(" ")

        /**
         * TMDB's person of that name (award-page.ts `searchPerson`): the exact name before a near one,
         * one who works in that role before another, then the better known. TMDB's own entry.
         */
        suspend fun person(tmdb: TmdbBrowse, named: String, role: AwardWinner.Role = AwardWinner.Role.actor, isKid: Boolean = false): JsonObject? {
            if (isKid) return null
            val found = tmdb.get("search/person", mapOf("query" to named, "include_adult" to "false")).arr("results").orEmpty()
            val want = plain(named)
            val words = want.split(' ').filter { it.isNotEmpty() }.toSet()
            val all = found.mapNotNull { e -> e.obj()?.let { o -> o.content("name")?.let { o to plain(it) } } }
            val near = all.filter { it.second == want }.ifEmpty {
                all.filter { n ->
                    val has = n.second.split(' ').filter { it.isNotEmpty() }.toSet()
                    has.isNotEmpty() && words.isNotEmpty() && (words.containsAll(has) || has.containsAll(words))
                }
            }
            val department = when (role) {
                AwardWinner.Role.actor -> "Acting"
                AwardWinner.Role.director -> "Directing"
                AwardWinner.Role.writer -> "Writing"
            }
            fun score(o: JsonObject): Double {
                val d = o.content("known_for_department")
                return (if (d == null || d == department) 1e6 else 0.0) + (o.num("popularity") ?: 0.0)
            }
            return near.map { it.first }.maxByOrNull { score(it) }
        }
    }
}
