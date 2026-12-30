package app.harbor.phone.pages.library

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.browse.PickedSaga
import app.harbor.core.browse.Saga
import app.harbor.core.browse.SagaFeed
import app.harbor.core.browse.SagaView
import app.harbor.core.browse.Sagas
import app.harbor.core.browse.TmdbBrowse
import app.harbor.phone.base.SagaRef
import app.harbor.tv.COLLECTIONS_CATALOG

fun Saga.ref() = SagaRef(id.toLong(), name, backdrop, count)

/** The film series, more at a time: Harbor's own choice first, then what TMDB has. */
class SagaList(private val feed: SagaFeed) {
    private var shown by mutableStateOf(feed.shown)
    var going by mutableStateOf(false)
        private set
    private var asked by mutableStateOf(false)

    val items: List<SagaRef> get() = (shown.picked + shown.found).map(Saga::ref).distinctBy { it.key }
    val stuck: Boolean get() = !going && shown.failure != null
    /** There are no more, or none at all were found as far as it looked. */
    val done: Boolean get() = shown.done || asked && !going && !stuck && items.isEmpty()

    /** Goes past pages with nothing new on them, but not without end: what stands last asks again once it is seen again. */
    suspend fun more() {
        if (going || shown.done) return
        going = true
        try {
            val had = items.size
            for (turn in 1..TURNS) {
                shown = feed.more()
                if (shown.done || shown.failure != null || items.size > had) break
            }
            asked = true
        } finally {
            going = false
        }
    }

    companion object {
        private const val TURNS = 3

        fun feed(tmdb: TmdbBrowse, kid: Boolean, query: String, category: String?): SagaFeed = Sagas(tmdb, kid) { it }.feed(
            COLLECTIONS_CATALOG.map { PickedSaga(it.id.toInt(), it.name, it.cats) },
            if (query.isNotBlank()) SagaView.Search(query) else if (category != null) SagaView.Category(category) else SagaView.All,
        )
    }
}
