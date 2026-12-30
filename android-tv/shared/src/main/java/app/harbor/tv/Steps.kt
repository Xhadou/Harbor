package app.harbor.tv

import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/** A step of a page that asks one thing at a time: up, or on its way there or away. */
@Stable
class UpStep internal constructor(val page: Any, /** The side it came from. */ val from: Float, private val among: Steps) {
    /** 0 is in place, 1 still to come, -1 passed. */
    var at by mutableFloatStateOf(0f)
        internal set
    /** Another step than the first has been here. */
    val moved: Boolean get() = among.moved
}

/** Which steps are up (the Mac's StepStage.swift). Each app draws them in its own way. */
@Stable
class Steps(private var page: Any, private var depth: Int) {
    var up by mutableStateOf(listOf(UpStep(page, 0f, this)))
        private set
    var moved = false
        private set

    fun turn(to: Any, deep: Int) {
        if (to != page) {
            val side = if (deep >= depth) 1f else -1f
            up.firstOrNull { it.page == page }?.at = -side
            // One called back while it still leaves turns round where it is.
            up.firstOrNull { it.page == to }?.let { it.at = 0f } ?: run { up = up + UpStep(to, side, this) }
            page = to
            moved = true
        }
        depth = deep
    }

    fun settle() { up = up.filter { it.page == page } }
}
