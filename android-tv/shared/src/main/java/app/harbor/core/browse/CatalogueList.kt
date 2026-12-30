package app.harbor.core.browse

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope

/**
 * The Catalogues page's list: what the search and the filters leave of it, the pinned ones first
 * and in their order, the others under their addon.
 */
class CatalogueList(
    val all: List<AddonCatalogue>,
    filter: Filter = Filter(),
    pinned: List<String> = emptyList(),
    hidden: Set<String> = emptySet(),
) {
    data class Source(val name: String, val logo: String?, val catalogues: List<AddonCatalogue>)

    data class Filter(val query: String = "", val type: String? = null, val addon: String? = null)

    val filtered: List<AddonCatalogue>
    val pinned: List<AddonCatalogue>
    /** Neither pinned nor hidden. */
    val shown: List<Source>
    /** Not pinned: what the list being arranged has below the pinned ones, the hidden among them. */
    val rest: List<Source>

    init {
        val q = filter.query.trim().lowercase()
        filtered = all.filter { c ->
            (filter.type == null || c.type == filter.type) && (filter.addon == null || c.addon == filter.addon) &&
                (q.isEmpty() || q in "${c.name} ${c.addon}".lowercase())
        }
        val byKey = filtered.associateBy { it.key }
        this.pinned = pinned.mapNotNull { byKey[it] }
        val pins = pinned.toSet()
        rest = sources(filtered.filter { it.key !in pins })
        shown = sources(filtered.filter { it.key !in pins && it.key !in hidden })
    }

    val types: List<String> get() = all.map { it.type }.distinct()
    val addons: List<Source> get() = sources(all)

    companion object {
        private fun sources(list: List<AddonCatalogue>): List<Source> =
            list.groupBy { it.addon }.map { (name, c) -> Source(name, c.first().logo, c) }

        /** `catalogsPinned` with one a place up or down. */
        fun move(pinned: List<String>, key: String, by: Int): List<String> {
            val i = pinned.indexOf(key)
            if (i < 0 || i + by !in pinned.indices) return pinned
            val out = pinned.toMutableList()
            java.util.Collections.swap(out, i, i + by)
            return out
        }

        /** `key` in the list, or out of it: `catalogsPinned` and `catalogsHidden`. */
        fun flip(list: List<String>, key: String): List<String> = if (key in list) list.filter { it != key } else list + key
    }
}

/** The rows of a page built at once: thirty titles, none that is empty. `held` is the profile's limit on rows. */
suspend fun PinnedCatalogues.shelves(
    section: PinnedCatalogues.Section, client: CatalogueClient, held: (List<RowSpec>) -> List<RowSpec> = { it },
): List<BrowseRow> = coroutineScope {
    held(rows(section, client)).map { s ->
        async {
            val items = try {
                s.fetch(1)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                emptyList()
            }
            val once = items.distinctBy { it.id }.take(30)
            if (once.isEmpty()) null else BrowseRow(key = s.key, title = s.title, items = once)
        }
    }.awaitAll().filterNotNull()
}
