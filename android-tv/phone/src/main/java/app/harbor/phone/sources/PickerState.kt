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

    private class Read(val of: FoundSources, val rows: List<TableSource>)
    private var read: Read? = null

    private fun reader(found: FoundSources, r: SourcesRequest): () -> Read {
        val list: List<ScoredStream> = if (r.download || center.host.kid) found.playable else found.all
        val anime = listOf("kitsu:", "mal:", "anilist:", "anidb:", "simkl:").any(r.title.id::startsWith)
        val dub = center.flag("showDubBadge")
        // What the phone can show is asked of Android the first time, which takes a moment.
        return { Read(found, SourceTable.readList(list, isEpisode = !r.title.isFilm, isAnime = anime, marksDub = dub, here = center.here)) }
    }

    /** Reads what was found, off the main thread; `refresh` then only lays it out. */
    suspend fun read(desk: SourceDesk, r: SourcesRequest) {
        val found = desk.found
        if (read?.of !== found) reader(found, r).let { work -> read = withContext(Dispatchers.Default) { work() } }
    }

    /** `asked`: by the viewer, so held rows give way. What was found since the last `read` follows with the next. */
    fun refresh(r: SourcesRequest, asked: Boolean) {
        all = read?.rows.orEmpty()
        addon?.let { a -> if (all.isNotEmpty() && all.none { it.addonKey == a }) addon = null }
        val rank = center.host.addons.withIndex().reversed().associate { (i, a) -> a.base to i }
        val here = addon?.let { a -> all.filter { it.addonKey == a } } ?: all
        filters = SourceTable.holding(filters, here)
        menus = SourceTable.menus(here, filters)
        addons = SourceTable.addons(all, rank)
        val inOrder = center.word("streamSort") == "addon" || StreamChoices.of(center.host.settings).priority.isNotEmpty()
        val newest = SourceTable.listed(all, filters, sort, addon, ranked = inOrder, rank = rank)
        val kept = SourcePick.growing(rows, newest, holding = holding && rows.isNotEmpty() && !asked) { it.id }
        rows = kept.rows
        changed = kept.changed
        last = if (r.download) null else center.playedLast(all.map { it.source }, r)?.let { c -> rows.firstOrNull { it.source == c }?.id }
    }
}
