package app.harbor.phone.base

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf

/**
 * When the bar at the bottom shrinks and comes back: 64 dp down in one movement of the finger, with what
 * it runs on, shrink it; a pull of 24 dp back up brings it back, wherever the page stands. All in dp.
 */
class BarRule {
    /** Pulled back, and not gone down since. */
    var back = false
        private set
    var shrunk = false
        private set
    /** Where the page turned last: its lowest point while it goes down, its highest once it is pulled back. */
    private var turn: Float? = null
    /** Where it stands, and where it stood when the finger came down. */
    private var at = 0f
    private var start = 0f
    private var most = 0f
    private var page: Any? = null

    /** The page stands `to` below its top, of `most` it can go. Past either end it only bounces, and that is no pull. */
    fun moved(to: Float, most: Float, page: Any) {
        val y = to.coerceAtLeast(0f).coerceAtMost(most.coerceAtLeast(0f))
        val shorter = most < this.most
        at = y
        this.most = most
        val turn = turn
        // One that opens at its top has the bar whole, as every top has. One that got shorter moved without a finger.
        if (page != this.page || shorter || turn == null) {
            if (page != this.page && y == 0f && shrunk) { back = true; shrunk = false }
            this.page = page; this.turn = y; start = y
            return
        }
        if (back) {
            if (y - turn > SLACK) { back = false; this.turn = y } else this.turn = minOf(turn, y)
        } else if (turn - y >= PULL) { back = true; this.turn = y; start = y } else this.turn = maxOf(turn, y)
        if (back || y == 0f) shrunk = false else if (y - start > SHRINKS) shrunk = true
    }

    /** The finger came down on the page. */
    fun touched() { start = at }

    /** Another tab: the bar is there whole, until its page goes down. */
    fun opens() { back = true; shrunk = false; page = null; turn = null }

    companion object {
        const val PULL = 24f
        /** So far down again, and a new pull counts from there. */
        const val SLACK = 4f
        const val SHRINKS = 64f
    }
}

/** The one bar there is, and how the pages under it move. */
class BarDesk {
    private val rule = BarRule()
    var shrunk by mutableStateOf(false)
        private set

    fun moved(to: Float, most: Float, page: Any) { rule.moved(to, most, page); shrunk = rule.shrunk }
    fun touched() = rule.touched()
    fun opens() { rule.opens(); shrunk = false }
}

val LocalBarDesk = staticCompositionLocalOf { BarDesk() }
