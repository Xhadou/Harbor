package app.harbor.phone.base

import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.harbor.phone.look.Theme
import app.harbor.tv.Meta
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart

/** The titles of a row as cards side by side, and which is in the middle. */
data class CardDeck(
    val titles: List<Meta>, val index: Int, val row: String,
    /** How far the middle card is drawn up, in dp, at most to the full view: so it is again after a page opened from it is left. */
    val lift: Float = 0f,
    /** That far is the full view. */
    val full: Boolean = false,
) {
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

/** How a card grows out of its picture, and how it is drawn up and pulled away. */
object CardLift {
    /** How much of the picture it grows out of lies over a card: all of it while the card is small, so none of its words show through. */
    fun cover(grown: Float): Float = ((0.7f - grown) / 0.4f).coerceIn(0f, 1f)

    /** Drawn up no further than this, in dp, it is still a card: it is swiped and pulled down as one. */
    const val NUDGE = 24f
    /** So far below its place, in dp, the card is let go of. */
    private const val AWAY = 40f
    /** How far a finger's speed carries on, in seconds: a flick is meant however little way the card had come. */
    private const val THROWN = 0.12f

    /** `pull`: how far below its place it is, in dp. `speed`: how fast it goes down, in dp a second. */
    fun closes(pull: Float, speed: Float, began: Float): Boolean = began <= NUDGE && pull + speed * THROWN > AWAY

    /** Not wholly between `from` and `to`: the row or page scrolls to it while the cards lie over it. */
    fun unseen(at: Int, size: Int, from: Int, to: Int): Boolean = at < from || at + size > to
}

/** What a card grows out of, and how round that is above and below. */
enum class CardPicture(val top: Dp, val bottom: Dp) {
    Poster(Theme.poster, Theme.poster),
    /** The lying picture of a big card, which has words under it. */
    Wide(20.dp, 0.dp),
}

/** That picture where it stands now. */
data class CardOrigin(val rect: Rect, val picture: CardPicture)

/** Where each picture that opens cards is on the screen, by row and title: a card grows out of its own and goes back into it. */
class Posters {
    private class Spot(val place: LayoutCoordinates, val picture: CardPicture)
    private val at = HashMap<String, Spot>()

    fun put(row: String, id: String, place: LayoutCoordinates, picture: CardPicture) { at["$row|$id"] = Spot(place, picture) }
    fun drop(row: String, id: String, place: LayoutCoordinates?) { if (at["$row|$id"]?.place === place) at.remove("$row|$id") }

    /** Null where it isn't to be seen. */
    fun of(row: String, id: String, within: LayoutCoordinates): CardOrigin? {
        val it = at["$row|$id"]?.takeIf { it.place.isAttached && within.isAttached } ?: return null
        val rect = within.localBoundingBoxOf(it.place, clipBounds = false)
        return CardOrigin(rect, it.picture).takeIf { rect.width > 0 && rect.overlaps(Rect(0f, 0f, within.size.width.toFloat(), within.size.height.toFloat())) }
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
