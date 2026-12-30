package app.harbor.phone.sources

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.picker.FoundSources
import app.harbor.core.picker.SourcePick
import app.harbor.core.picker.SourceTable
import app.harbor.core.picker.StreamChoices
import app.harbor.core.picker.TableSource
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.SourceSort
import app.harbor.phone.base.SourcesRequest
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * The list as it stands: what narrows it, its order, and the rows as they are drawn (stremio-layout.tsx). While
 * somebody reads further down no row moves or goes; what they ask for applies at once.
 */
class PickerState(private val center: SourceCenter) {
    var all by mutableStateOf(emptyList<TableSource>())
        private set
    var rows: List<TableSource> = emptyList()
        private set
    /** The held rows are no longer what the list would show. */
    var changed = false
        private set
    /** The row of the source played last. */
    var last by mutableStateOf<String?>(null)
        private set
    var filters by mutableStateOf(emptyMap<SourceTable.Dim, String>())
    /** The addon whose sources alone are shown. */
    var addon by mutableStateOf<String?>(null)
    var menus by mutableStateOf(emptyList<SourceTable.Menu>())
        private set
    var addons by mutableStateOf(emptyList<SourceTable.AddonCount>())
        private set
    /** Somebody reads further down. */
    var holding = false

    /** Chosen here; it is saved to the profile as well, which may take a moment. */
    private var chosen by mutableStateOf<SourceSort?>(null)
    val sort: SourceSort get() = chosen ?: center.sourceSort
    fun sort(by: SourceSort) {
        if (by == sort) return
        chosen = by
        center.host.change("sourceSort", kotlinx.serialization.json.JsonPrimitive(by.text))
    }

    val narrows: Boolean get() = addon != null || filters.isNotEmpty() || sort != SourceSort.default

    /** What was found, read: its rows, and which of them are marked. */
    private class Read(val of: FoundSources, val at: SourcesRequest, val rows: List<TableSource>, val best: ScoredStream?, val last: ScoredStream?)
    /** What the list is laid out by. */
    private data class Wish(val filters: Map<SourceTable.Dim, String>, val addon: String?, val sort: SourceSort, val inOrder: Boolean, val rank: Map<String, Int>)
    private class Laid(val of: Read?, val by: Wish, val filters: Map<SourceTable.Dim, String>, val addon: String?, val menus: List<SourceTable.Menu>, val addons: List<SourceTable.AddonCount>, val rows: List<TableSource>)

    private var read: Read? = null
    private var laid: Laid? = null
    private val reading = Mutex()

    /** The best match among the rows: one this phone can show, where there is one. */
    val match: ScoredStream? get() = read?.best

    /** Reads what was found and lays it out, both off the main thread; `refresh` then only shows it. */
    suspend fun read(desk: SourceDesk, r: SourcesRequest) = reading.withLock {
        val found = desk.found
        val was = read?.takeIf { it.of === found }
        if (was?.at == r) return@withLock
        val wish = wish()
        val dub = center.flag("showDubBadge")
        val now = withContext(Dispatchers.Default) {
            val rows = was?.rows ?: rows(found, r, dub)
            Read(found, r, rows, if (was != null) was.best else best(found, rows), if (r.download) null else center.playedLast(rows.map { it.source }, r))
                .let { it to lay(it, wish) }
        }
        read = now.first
        laid = now.second
    }

    private fun rows(found: FoundSources, r: SourcesRequest, dub: Boolean): List<TableSource> {
        val list = if (r.download || !center.opensPages) found.playable else found.all
        val anime = listOf("kitsu:", "mal:", "anilist:", "anidb:", "simkl:").any(r.title.id::startsWith)
        return SourceTable.readList(list, isEpisode = !r.title.isFilm, isAnime = anime, marksDub = dub, here = center.here)
    }

    private fun best(found: FoundSources, rows: List<TableSource>): ScoredStream? {
        val first = found.primary ?: return null
        val here = center.here ?: return first
        return if (here.check(first.parsed).plays) first else rows.firstOrNull { it.playable.plays }?.source ?: first
    }

    private fun wish(): Wish = Wish(
        filters, addon, sort, center.word("streamSort") == "addon" || StreamChoices.of(center.host.settings).priority.isNotEmpty(),
        center.host.addons.withIndex().reversed().associate { (i, a) -> a.base to i },
    )

    private fun lay(read: Read?, by: Wish): Laid {
        val all = read?.rows.orEmpty()
        val addon = by.addon?.takeIf { a -> all.isEmpty() || all.any { it.addonKey == a } }
        val here = if (addon == null) all else all.filter { it.addonKey == addon }
        val filters = SourceTable.holding(by.filters, here)
        return Laid(
            read, by, filters, addon, SourceTable.menus(here, filters), SourceTable.addons(all, by.rank),
            SourceTable.listed(all, filters, by.sort, addon, ranked = by.inOrder, rank = by.rank),
        )
    }

    /** `asked`: by the viewer, so held rows give way. What was found since the last `read` follows with the next. */
    fun refresh(asked: Boolean) {
        val wish = wish()
        val now = laid?.takeIf { it.of === read && it.by == wish } ?: lay(read, wish).also { laid = it }
        all = now.of?.rows.orEmpty()
        addon = now.addon
        filters = now.filters
        menus = now.menus
        addons = now.addons
        val kept = SourcePick.growing(rows, now.rows, holding = holding && rows.isNotEmpty() && !asked) { it.id }
        rows = kept.rows
        changed = kept.changed
        last = read?.last?.let { c -> rows.firstOrNull { it.source == c }?.id }
    }
}
