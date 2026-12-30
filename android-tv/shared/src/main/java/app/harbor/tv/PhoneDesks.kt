package app.harbor.tv

import app.harbor.core.library.SearchSources

/** The TV's way of asking for titles, for the phone's search. */
class TitleSources(private val addons: () -> List<Addon>, private val tmdbKey: () -> String?, private val anime: () -> Boolean) : SearchSources {
    override suspend fun titles(query: String, show: (List<Row>, failed: Boolean) -> Unit) =
        kotlinx.coroutines.coroutineScope { search(this, searchSources(query, addons(), tmdbKey(), anime())) { show(it.rows, it.failed) } }
}

/** The watchlist a profile without a Stremio login keeps with Harbor. */
fun Vault.keptTitles(syncId: String): List<app.harbor.core.library.KeptTitle> = titles(syncId).map { app.harbor.core.library.KeptTitle(it.item, it.forms) }
