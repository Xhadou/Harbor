package app.harbor.core.titles

import app.harbor.core.library.PageModel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

data class ReviewsState(
    val order: ReviewOrder = ReviewOrder.liked,
    val page: EpisodeReviews.Page? = null,
    val fetching: Boolean = false,
)

/** What people say about an episode. */
class ReviewsModel(scope: CoroutineScope, private val reviews: EpisodeReviews) : PageModel<ReviewsState>(scope, ReviewsState()) {
    fun load(order: ReviewOrder = now.order) = scope.launch {
        set { copy(order = order, page = null, fetching = true) }
        val p = attempt { reviews.first(order) }
        if (now.order == order) set { copy(page = p, fetching = false) }
    }

    fun next() = scope.launch {
        val had = now.page ?: return@launch
        if (now.fetching || had.more.isEmpty()) return@launch
        set { copy(fetching = true) }
        val p = attempt { reviews.next() }
        set {
            copy(
                page = if (p == null) had else EpisodeReviews.Page(order.sorted((had.reviews + p.reviews).distinctBy { it.id }), p.failed, p.more),
                fetching = false,
            )
        }
    }
}
