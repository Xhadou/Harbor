package app.harbor.core.browse

import app.harbor.tv.Meta
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/** A row a page can have, and where its titles come from; pages count from 1. */
data class RowSpec(
    val key: String,
    val title: String,
    /** A line over the title, on Discover. */
    val kicker: String? = null,
    /** The addon whose catalogue it is. */
    val addon: String? = null,
    /** Numbered 1, 2, 3. */
    val ranked: Boolean = false,
    /** The profile put it here itself (a pinned catalogue, a collection): shown whole. */
    val own: Boolean = false,
    /** It may show what other rows show. */
    val repeats: Boolean = false,
    val pages: Boolean = true,
    /** The rows it shares its titles with, where `Repeats.Franchise` keeps them apart. */
    val pool: String = "",
    val fetch: suspend (Int) -> List<Meta>,
) {
    val mayRepeat: Boolean get() = repeats || own
}

data class BrowseRow(
    val key: String,
    val title: String,
    val kicker: String? = null,
    val addon: String? = null,
    val items: List<Meta>,
    val ranked: Boolean = false,
    /** Scrolled to its end, the row has more to ask for: `RowsLoader.more(key)`. */
    val hasMore: Boolean = false,
)

/** A page as far as it has loaded. */
data class BrowsePage(
    val hero: List<Meta> = emptyList(),
    val rows: List<BrowseRow> = emptyList(),
    val state: State = State.Loading,
    /** Rows that couldn't be loaded: `retry()` asks for them again. */
    val missing: List<String> = emptyList(),
    /** The same, empty, each with how many of `rows` stand before its place. */
    val gaps: List<Gap> = emptyList(),
) {
    sealed class State {
        /** Rows may already be there; more are on their way. */
        data object Loading : State()
        data object Ready : State()
        /** Everything answered and there is nothing to show. */
        data object Empty : State()
        data class Failed(val why: BrowseFailure) : State()
    }

    data class Gap(val row: BrowseRow, val at: Int)

    /** `rows` with the gaps in their places. */
    val whole: List<BrowseRow>
        get() {
            val out = rows.toMutableList()
            for (g in gaps.asReversed()) out.add(minOf(g.at, out.size), g.row)
            return out
        }
}

/** How a page's rows live together. */
data class RowRules(
    val repeats: Repeats = Repeats.Once,
    /** A row left with fewer is not shown. */
    val least: Int = 4,
    val most: Int = 30,
    /** A first page this long has a second. */
    val fullPage: Int = 14,
    /** With ten titles or more, the row "trending" becomes this numbered one. */
    val topTen: String? = null,
    /** The pages past which a row stops. */
    val mostPages: Int = Int.MAX_VALUE,
    /** A page with fewer is the row's last. */
    val leastPage: Int = 1,
    /** A row left shorter than this by the others gets its next pages at once. */
    val fill: Int = 0,
) {
    sealed class Repeats {
        /** A title shows once on the page, in the first row that has it (Movies, Kids). */
        data object Once : Repeats()
        /** Rows may repeat each other, not the big picture (Shows). */
        data object NotHero : Repeats()
        /** Once, but a row short of `least` is topped up from its own list; `first` choose first (Discover). */
        data class TopUp(val least: Int, val first: List<String>) : Repeats()
        /** A show and its later seasons are one title, shown once within each pool of rows (Anime). */
        data object Franchise : Repeats()
        data object Any : Repeats()
    }
}

/** What asking for a row's next page came to. */
sealed class More {
    /** So many titles more stand in the row: none where others on the page had them all. */
    data class Came(val count: Int) : More()
    data object Failed : More()
    /** It is being fetched already, for somebody else. */
    data object Busy : More()
    /** The row has no more to give. */
    data object End : More()
}

/**
 * Loads a page of rows: all are asked at once and each is shown, in its place, as it comes. `page`
 * is the page now; `load()` returns when the first pages are in. Cancelling its caller stops it.
 */
class RowsLoader(
    /** What the page is made of, whatever stands in for it now. */
    private val made: List<RowSpec>,
    private val rules: RowRules = RowRules(),
    /** Used instead when none of the rows gave anything: Cinemeta's lists where TMDB can't be asked. */
    private val fallback: List<RowSpec> = emptyList(),
    private val hero: suspend () -> List<Meta> = { emptyList() },
    private val fallbackHero: suspend () -> List<Meta> = { emptyList() },
) {
    private data class Loaded(val items: List<Meta>, val page: Int, val hasMore: Boolean)

    private val lock = Any()
    private var specs = made
    private val rows = HashMap<String, Loaded>()
    private val failures = HashMap<String, BrowseFailure>()
    private var shownHero = emptyList<Meta>()
    private var state: BrowsePage.State = BrowsePage.State.Loading
    private val busy = HashSet<String>()
    private val waiting = HashMap<String, CompletableDeferred<More>>()
    /** What the page had before it was asked for anew, the rows of it that stand in here, and what couldn't be got. */
    private var beforeRows = emptyMap<String, Loaded>()
    private var beforeHero = emptyList<Meta>()
    private val stood = HashSet<String>()
    private val owed = HashMap<String, BrowseFailure>()
    private var heroOwed = false

    private val shown = MutableStateFlow(BrowsePage())
    val page: StateFlow<BrowsePage> = shown.asStateFlow()

    private fun build(): BrowsePage {
        val arranged = arrange(specs.mapNotNull { s -> rows[s.key]?.let { Triple(s, it.items, it.hasMore) } }, shownHero, rules)
        val failed = specs.withIndex().filter { it.value.key in failures }
        // A row under another name ("top10") stands before them all.
        val places = if (failed.isEmpty()) emptyMap() else specs.withIndex().associate { it.value.key to it.index }
        return BrowsePage(
            shownHero, arranged, state, failed.map { it.value.key },
            failed.map { (i, s) ->
                BrowsePage.Gap(
                    BrowseRow(s.key, s.title, s.kicker, s.addon, emptyList(), s.ranked),
                    arranged.takeWhile { (places[it.key] ?: -1) < i }.size,
                )
            },
        )
    }

    private fun tell() = synchronized(lock) { shown.value = build() }

    /** What the page's own rows have, as it came, before they took titles from each other. */
    fun held(of: (String) -> Boolean): List<Meta> =
        synchronized(lock) { specs.filter { !it.own && of(it.key) }.flatMap { rows[it.key]?.items.orEmpty() } }

    /** Before `load`, for a page asked for anew: what this loader can't get stays as the old one had it. */
    fun follows(old: RowsLoader) {
        val (r, h) = synchronized(old.lock) { old.rows.toMap() to old.shownHero }
        synchronized(lock) { beforeRows = r; beforeHero = h }
    }

    private fun standIn() {
        if (rows.keys.none { it !in stood }) return
        for (k in owed.keys) if (k !in rows) beforeRows[k]?.let { rows[k] = it; stood.add(k) }
        if (shownHero.isEmpty() && heroOwed) shownHero = beforeHero
    }

    /** Loads the page from the start. What is there stays until its row has come again. */
    suspend fun load(): BrowsePage {
        synchronized(lock) {
            state = BrowsePage.State.Loading
            if (specs.map { it.key } != made.map { it.key }) { specs = made; rows.clear(); failures.clear() }
        }
        tell()
        coroutineScope {
            launch { showHero(hero) }
            ask(specs)
        }
        val instead = synchronized(lock) { specs.none { !it.own && it.key in rows } && fallback.isNotEmpty() && owed.isEmpty() }
        if (instead) {
            val first = synchronized(lock) {
                val kept = failures.toMap()
                failures.clear()
                specs = fallback
                kept
            }
            coroutineScope {
                launch { showHero(fallbackHero) }
                ask(fallback)
            }
            synchronized(lock) { if (rows.isEmpty() && failures.isEmpty()) failures.putAll(first) }
        }
        fill()
        currentCoroutineContext().ensureActive()
        settle()
        return page.value
    }

    private suspend fun fill() {
        if (rules.fill <= 0) return
        repeat(4) {
            val short = synchronized(lock) {
                val counts = build().rows.associate { it.key to it.items.size }
                specs.map { it.key }.filter { rows[it]?.hasMore == true && (counts[it] ?: 0) < rules.fill }
            }
            if (short.isEmpty()) return
            coroutineScope { short.forEach { k -> launch { more(k) } } }
        }
    }

    /** Asks again for the rows that didn't come. */
    suspend fun retry(): BrowsePage {
        val missing = synchronized(lock) { specs.filter { it.key in failures } }
        if (missing.isEmpty()) return page.value
        synchronized(lock) { state = BrowsePage.State.Loading }
        tell()
        ask(missing)
        settle()
        return page.value
    }

    /** Asks again for one of them. False when it didn't come this time either. */
    suspend fun retry(key: String): Boolean {
        val spec = synchronized(lock) {
            val s = specs.firstOrNull { it.key == key }
            if (s == null || key !in failures || !busy.add(key)) return true
            s
        }
        var came = false
        try {
            ask(listOf(spec))
            came = synchronized(lock) { key !in failures }
        } finally {
            free(key, if (came) More.Came(0) else More.Failed)
        }
        if (synchronized(lock) { state != BrowsePage.State.Loading }) settle()
        return came
    }

    private fun settle() {
        synchronized(lock) {
            state = when {
                rows.isNotEmpty() -> BrowsePage.State.Ready
                failures.isEmpty() && owed.isEmpty() -> BrowsePage.State.Empty
                else -> BrowsePage.State.Failed(specs.firstNotNullOfOrNull { failures[it.key] ?: owed[it.key] } ?: BrowseFailure.Unreachable)
            }
        }
        tell()
    }

    private suspend fun showHero(from: suspend () -> List<Meta>) {
        val list = try {
            from()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            emptyList()
        }
        synchronized(lock) {
            if (list.isEmpty() && beforeHero.isEmpty()) return
            if (list.isEmpty()) { heroOwed = true; standIn() } else shownHero = list
        }
        tell()
    }

    private suspend fun ask(list: List<RowSpec>) = coroutineScope {
        for (s in list) {
            launch {
                val answer = try {
                    Result.success(s.fetch(1))
                } catch (e: CancellationException) {
                    if (!currentCoroutineContext().isActive) throw e
                    Result.failure(e)
                } catch (e: Exception) {
                    Result.failure(e)
                }
                synchronized(lock) {
                    answer.fold(
                        { items ->
                            failures.remove(s.key); owed.remove(s.key); stood.remove(s.key)
                            val own = items.distinctBy { it.id }
                            if (own.isEmpty()) rows.remove(s.key)
                            else rows[s.key] = Loaded(own.take(rules.most), 1, s.pages && items.size >= rules.fullPage && own.size < rules.most)
                        },
                        { e -> if (s.key in beforeRows) owed[s.key] = BrowseFailure.of(e) else failures[s.key] = BrowseFailure.of(e) },
                    )
                    standIn()
                    shown.value = build()
                }
            }
        }
    }

    /**
     * The next page of a row, when its end comes into view. Asked twice at once, it is fetched
     * once, and the second is told so, or waits for what comes of it (`joining`).
     */
    suspend fun more(key: String, joining: Boolean = false): More {
        var other: CompletableDeferred<More>? = null
        val asked = synchronized(lock) {
            val spec = specs.firstOrNull { it.key == key }
            val row = rows[key]
            if (spec == null || row == null || !row.hasMore) return More.End
            if (!busy.add(key)) {
                if (!joining) return More.Busy
                other = waiting.getOrPut(key) { CompletableDeferred() }
                null
            } else spec to row
        }
        if (asked == null) return other!!.await()
        var answer: More = More.Came(0)
        try {
            answer = next(asked.first, asked.second)
        } finally {
            free(key, answer)
        }
        return answer
    }

    private fun free(key: String, answer: More) {
        val w = synchronized(lock) { busy.remove(key); waiting.remove(key) }
        w?.complete(answer)
    }

    private suspend fun next(spec: RowSpec, row: Loaded): More {
        val got = try {
            spec.fetch(row.page + 1)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            return More.Failed
        }
        synchronized(lock) {
            val now = rows[spec.key]
            if (now == null || now.page != row.page) return More.Came(0)
            fun count() = build().rows.firstOrNull { it.key == spec.key }?.items?.size ?: 0
            val had = count()
            val items = (now.items + got).distinctBy { it.id }.take(rules.most)
            val page = now.page + 1
            rows[spec.key] = Loaded(items, page, got.size >= rules.leastPage && items.size < rules.most && page < rules.mostPages)
            shown.value = build()
            return More.Came(maxOf(0, count() - had))
        }
    }
}

/** The rows as the page shows them: repeats taken out by its rules, short ones left out. */
fun arrange(loaded: List<Triple<RowSpec, List<Meta>, Boolean>>, hero: List<Meta>, rules: RowRules): List<BrowseRow> {
    val seen = hero.mapTo(HashSet()) { it.id }
    val top = mutableListOf<BrowseRow>()
    var rest = loaded
    val trending = loaded.firstOrNull { it.first.key == "trending" }
    if (rules.topTen != null && trending != null && trending.second.size >= 10) {
        val ten = trending.second.take(10)
        top += BrowseRow("top10", rules.topTen, items = ten, ranked = true)
        if (rules.repeats == RowRules.Repeats.Once) ten.forEach { seen.add(it.id) }
        rest = rest.filterNot { it.first.key == "trending" }
    }
    val shown = HashMap<String, List<Meta>>()
    when (val repeats = rules.repeats) {
        RowRules.Repeats.Any -> for ((s, items) in rest) shown[s.key] = items
        RowRules.Repeats.NotHero -> for ((s, items) in rest) shown[s.key] = if (s.mayRepeat) items else items.filter { it.id !in seen }
        RowRules.Repeats.Once -> for ((s, items) in rest) shown[s.key] = if (s.mayRepeat) items else items.filter { seen.add(it.id) }
        RowRules.Repeats.Franchise -> {
            val held = hero.mapTo(HashSet()) { franchiseName(it.name).lowercase() }
            val pools = HashMap<String, HashSet<String>>()
            for ((s, items) in rest) {
                shown[s.key] = if (s.mayRepeat) items else items.mapNotNull { m ->
                    val name = franchiseName(m.name)
                    if (pools.getOrPut(s.pool) { HashSet(held) }.add(name.lowercase())) m.copy(name = name) else null
                }
            }
        }
        is RowRules.Repeats.TopUp -> {
            val guarded = seen.toSet()
            val firsts = repeats.first.mapNotNull { k -> rest.firstOrNull { it.first.key == k || it.first.key.startsWith("$k:") } }
            for ((s, items) in firsts + rest) {
                if (s.key in shown) continue
                if (s.mayRepeat) { shown[s.key] = items; continue }
                val taken = items.filter { seen.add(it.id) }.toMutableList()
                val ids = taken.mapTo(HashSet()) { it.id }
                // First from what other rows show, and only then from the big picture.
                for (hold in listOf(guarded, emptySet())) {
                    if (taken.size >= repeats.least) break
                    for (m in items) if (taken.size < repeats.least && m.id !in hold && ids.add(m.id)) taken.add(m)
                }
                shown[s.key] = taken
            }
        }
    }
    return top + rest.mapNotNull { (s, _, more) ->
        val items = shown[s.key].orEmpty()
        if (items.isEmpty() || (!s.own && items.size < rules.least)) null
        else BrowseRow(s.key, s.title, s.kicker, s.addon, items, s.ranked, more)
    }
}

private const val SPACE = "[ \\t\\n\\x0B\\f\\r]"
private val seasonTails = listOf(
    "$SPACE*[-:(]?$SPACE*(?:1st|2nd|3rd|4th|5th|6th|7th|8th|9th|10th|11th|12th|First|Second|Third|Fourth|Fifth|Sixth|Seventh|Eighth|Ninth|Tenth|Final|Last)$SPACE+(?:Season|Cour|Part|Chapter)\\b.*$",
    "$SPACE*[-:(]?$SPACE*Season$SPACE+[0-9]+\\b.*$",
    "$SPACE*[-:(]?$SPACE*S[0-9]+(?:$SPACE|\\)|:|$).*",
    "$SPACE*[-:(]?$SPACE*(?:Part|Cour|Chapter)$SPACE+[0-9]+\\b.*$",
    "$SPACE*[-:(]?$SPACE*(?:II|III|IV|V|VI|VII|VIII|IX|X)\\b[) \\t\\n\\x0B\\f\\r:-]*$",
).map { Regex(it, RegexOption.IGNORE_CASE) } + Regex("$SPACE+[-:(]*$SPACE*(?:19|20)[0-9]{2}[) \\t\\n\\x0B\\f\\r:]*$")
private val trailing = Regex("[ \\t\\n\\x0B\\f\\r°'.\"’˚_:-]+$")

/** A title without the season or part it is of: "Bleach" for "Bleach Season 2". */
fun franchiseName(name: String): String =
    seasonTails.fold(name) { t, re -> re.replace(t, "") }.replace(trailing, "").trim()
