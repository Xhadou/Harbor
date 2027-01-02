package app.harbor.phone.base

import androidx.compose.runtime.compositionLocalOf
import app.harbor.tv.Meta
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/** The titles of a row as cards side by side, and which is in the middle. */
data class CardDeck(val titles: List<Meta>, val index: Int, val row: String) {
    val shown: Meta get() = titles[index]

    /** The row has changed: the title in the middle stays there, if it is still in it. */
    fun takes(latest: List<Meta>): CardDeck {
        if (latest.isEmpty()) return this
        val at = latest.indexOfFirst { it.id == shown.id }
        return copy(titles = latest, index = if (at >= 0) at else minOf(index, latest.lastIndex))
    }

    companion object {
        fun of(titles: List<Meta>, id: String, row: String): CardDeck? {
            val each = titles.distinctBy { it.id }
            val at = each.indexOfFirst { it.id == id }
            return if (at < 0) null else CardDeck(each, at, row)
        }
    }
}

/** What a card does when it is let go after a drag. */
object CardDrag {
    enum class End { Open, Close, Stay }
    /** So much of the height, dragged or flicked, is meant. */
    private const val PART = 0.18f
    /** So much of the height, flicked the other way, takes a drag back. Less is a finger shifting as it lifts. */
    private const val BACK = 0.05f

    /** `dx`, `dy`: how far it moved; `ahead`: where it would end up at the speed it was let go with. */
    fun end(dx: Float, dy: Float, ahead: Float, height: Float): End {
        if (abs(dy) <= abs(dx)) return End.Stay
        val enough = height * PART
        if ((if (dy < 0) ahead - dy else dy - ahead) >= height * BACK) return End.Stay
        return when {
            dy < 0 -> if (min(dy, ahead) < -enough) End.Open else End.Stay
            max(dy, ahead) > enough -> End.Close
            else -> End.Stay
        }
    }
}

/** Where a tap on a card opens the swipeable cards: the row's titles as they are now, and how it goes on. */
class DeckSource(val row: String, val titles: () -> List<Meta>, val goesOn: (() -> Unit)? = null, /** What says that the row may have changed. */ val changes: Flow<*> = emptyFlow<Unit>()) {
    /** The titles now, and again as the row changes: reading them alone tells nobody. */
    fun latest(): Flow<List<Meta>> = changes.map { titles() }.onStart { emit(titles()) }.distinctUntilChanged()
}

/** A child's cards open their pages as they always did. */
fun DeckSource.forViewer(kid: Boolean): DeckSource? = takeUnless { kid }

val LocalOpensDeck = compositionLocalOf<DeckSource?> { null }
