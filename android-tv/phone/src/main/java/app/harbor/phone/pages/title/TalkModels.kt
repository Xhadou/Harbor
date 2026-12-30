package app.harbor.phone.pages.title

import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.base.tr
import app.harbor.core.titles.TitleComment
import app.harbor.core.tracking.AniListThreads
import app.harbor.core.tracking.CommentThread
import app.harbor.core.tracking.Letterboxd
import app.harbor.core.tracking.LetterboxdReviews
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

internal suspend fun <T> quietly(ask: suspend () -> T): T? = try {
    ask()
} catch (e: CancellationException) {
    throw e
} catch (e: Exception) {
    null
}

/** AniList's threads on an anime, and the comments in one. */
@Stable
class ThreadsModel(private val talk: AniListThreads, private val scope: CoroutineScope) {
    var revealed by mutableStateOf(false)
    var connected by mutableStateOf<Boolean?>(null)
        private set
    var threads by mutableStateOf<List<CommentThread>?>(null)
        private set
    var more by mutableStateOf(false)
        private set
    var failed by mutableStateOf(false)
        private set
    var open by mutableStateOf<CommentThread?>(null)
        private set
    var comments by mutableStateOf<List<TitleComment>?>(null)
        private set
    var missed by mutableStateOf(false)
        private set
    private var page = 1
    private var fetching = false

    fun load() {
        val there = talk.isConnected
        connected = there
        if (!there) {
            threads = null; open = null
            return
        }
        scope.launch {
            val got = quietly { talk.list(1) }
            page = 1
            threads = got?.first.orEmpty()
            more = got?.second == true
            failed = got == null
        }
    }

    fun next() {
        if (!more || fetching) return
        fetching = true
        scope.launch {
            val got = quietly { talk.list(page + 1) }
            fetching = false
            if (got == null) return@launch
            page += 1
            val had = threads.orEmpty()
            val ids = had.map { it.id }.toSet()
            threads = had + got.first.filter { it.id !in ids }
            more = got.second
        }
    }

    fun enter(t: CommentThread) {
        comments = null; missed = false; open = t
        scope.launch {
            val got = quietly { talk.comments(t.id) }
            if (open?.id != t.id) return@launch
            comments = got.orEmpty()
            missed = got == null
        }
    }

    fun leave() { open = null }
}

/** A film's reviews on Letterboxd (LetterboxdModel). */
@Stable
class LetterboxdTalkModel(private val site: Letterboxd, private val imdb: String, private val scope: CoroutineScope) {
    var sort by mutableStateOf(LetterboxdReviews.Sort.entries.first())
        private set
    var revealed by mutableStateOf(false)
    var reviews by mutableStateOf<LetterboxdReviews?>(null)
        private set
    private var turn = 0
    private var looked = false

    fun look() {
        if (looked) return
        looked = true
        read()
    }

    fun order(to: LetterboxdReviews.Sort) {
        if (to == sort) return
        sort = to
        read()
    }

    fun read() {
        val now = ++turn
        reviews = null
        scope.launch {
            val got = quietly { site.reviews(imdb, sort) } ?: LetterboxdReviews()
            if (now == turn) reviews = got
        }
    }
}

/** How long ago something was written. */
fun ago(ms: Long, now: Long = System.currentTimeMillis()): String {
    val mins = maxOf(0, (now - ms) / 60_000)
    val hours = mins / 60
    val days = hours / 24
    return when {
        mins < 1 -> tr("just now")
        mins < 60 -> tr("{n}m ago", "n" to mins)
        hours < 24 -> tr("{n}h ago", "n" to hours)
        days < 30 -> tr("{n}d ago", "n" to days)
        else -> tr("{n}mo ago", "n" to days / 30)
    }
}
