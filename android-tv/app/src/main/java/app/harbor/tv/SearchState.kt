package app.harbor.tv

import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * What Search shows: the query typed so far, its results (TitleSearch.kt), or a genre's titles
 * picked while the query is empty, and the profile's recent searches.
 */
class SearchState internal constructor(
    private val prefs: SharedPreferences, private val scope: CoroutineScope, private val profile: () -> String?,
    /** Whom a query is asked; read off the thread that draws, as the TMDB key comes out of the vault. */
    private val sources: (String) -> List<SearchSource>,
) {
    var query by mutableStateOf("")
        private set
    /** Results for the query or the picked genre; null while there is neither. */
    internal var results by mutableStateOf<Found?>(null)
    var loading by mutableStateOf(false)
        private set
    var genre by mutableStateOf<String?>(null)
        private set
    var recent by mutableStateOf<List<String>>(emptyList())
        private set
    private var job: Job? = null

    private fun key() = "recentSearches/${profile() ?: "-"}"

    fun reset() {
        job?.cancel()
        query = ""
        genre = null
        results = null
        loading = false
        recent = prefs.getString(key(), null)?.split('\n')?.filter { it.isNotBlank() }.orEmpty()
    }

    fun type(text: String) = set(query + text)
    fun delete() = set(query.dropLast(1))

    /** Sets the query; the search runs once typing pauses, so each letter does not start one. */
    fun set(q: String) {
        query = q.take(60)
        genre = null
        job?.cancel()
        if (query.isBlank()) { results = null; loading = false; return }
        loading = true
        val term = query.trim()
        job = scope.launch {
            delay(350)
            val asked = kotlinx.coroutines.withContext(Dispatchers.Default) { sources(term) }
            search(scope, asked) { results = it; loading = false }
        }
    }

    fun browse(g: String) {
        job?.cancel()
        query = ""
        genre = g
        loading = true
        job = scope.launch {
            search(scope, listOf("movie", "series").map { type ->
                SearchSource(SearchSource.Kind.CINEMETA) { Stremio.catalog(Stremio.CINEMETA, type, "top/genre=$g") }
            }) { f -> results = Found(f.rows.map { Row("$g ${it.title.lowercase()}", it.items) }, f.failed); loading = false }
        }
    }

    /** Keeps the query among the profile's recent searches, newest first. */
    fun keep() {
        val q = query.trim().takeIf { it.isNotEmpty() } ?: return
        recent = (listOf(q) + recent.filterNot { it.equals(q, ignoreCase = true) }).take(8)
        prefs.edit().putString(key(), recent.joinToString("\n")).apply()
    }
}
