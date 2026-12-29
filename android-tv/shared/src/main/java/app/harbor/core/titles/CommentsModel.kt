package app.harbor.core.titles

import app.harbor.core.library.PageModel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

data class CommentsState(
    val order: CommentOrder = CommentOrder.likes,
    /** Null until the first page. */
    val list: List<TitleComment>? = null,
    val failed: Boolean = false,
    val more: Boolean = false,
    val fetching: Boolean = false,
    val replies: Map<Int, List<TitleComment>> = emptyMap(),
    /** Stars the profile gave it. */
    val stars: Int? = null,
)

/** Trakt's comments under a title or an episode. */
class CommentsModel(scope: CoroutineScope, private val trakt: TraktComments) : PageModel<CommentsState>(scope, CommentsState()) {
    private var page = 1
    private var turn = 0

    fun load() = scope.launch {
        val mine = ++turn
        page = 1
        set { copy(failed = false, fetching = true) }
        val found = attempt { trakt.list(now.order, 1) }
        if (mine != turn) return@launch
        set { copy(list = found ?: list, failed = found == null && list == null, more = (found?.size ?: 0) >= TraktComments.PAGE, fetching = false) }
        if (trakt.me != null) attempt { trakt.rating() }?.let { r -> set { copy(stars = r) } }
    }

    fun next() = scope.launch {
        if (now.fetching || !now.more) return@launch
        val mine = turn
        set { copy(fetching = true) }
        val found = attempt { trakt.list(now.order, page + 1) }
        if (mine != turn) return@launch
        if (found != null) page++
        set { copy(list = found?.let { f -> (list.orEmpty() + f).distinctBy { it.id } } ?: list, more = found == null || found.size >= TraktComments.PAGE, fetching = false) }
    }

    fun order(by: CommentOrder) {
        if (by == now.order) return
        set { copy(order = by, list = null) }
        load()
    }

    fun openReplies(id: Int) = scope.launch {
        attempt { trakt.replies(id) }?.let { r -> set { copy(replies = replies + (id to r)) } }
    }

    /** False when Trakt didn't take it. */
    suspend fun write(words: String, spoiler: Boolean): Boolean {
        val made = attempt { trakt.write(words, spoiler) } ?: return false
        set { copy(list = listOf(made) + list.orEmpty()) }
        return true
    }

    fun rate(stars: Int?) = scope.launch {
        val was = now.stars
        set { copy(stars = stars) }
        if (attempt { trakt.rate(stars) } == null) set { copy(stars = was) }
    }
}
