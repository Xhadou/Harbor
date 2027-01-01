package app.harbor.phone.pages.start

import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.dp
import app.harbor.phone.look.LocalReduced
import app.loaf.cat.LoafOpening
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeoutOrNull

/**
 * The name coming about over the first page, once per start. It begins with the bun Android shows until then
 * (`loaf_bun`). Whoever came for something, by a link, a notice or with a finger on the glass, doesn't wait for it.
 */
class StartOpening {
    var over by mutableStateOf(false)
        private set
    /** Android's own start screen is away. */
    var seen by mutableStateOf(false)
    var hurries by mutableStateOf(false)
        private set

    fun hurry() { hurries = true }
    fun end() { over = true }

    companion object {
        /** Where no start screen says that it is away. */
        const val UNTOLD_MS = 600L
    }
}

/** What covers the page while the app starts. What comes up by itself, a keyboard or the look at a finger, would stand over it. */
val LocalOpening = staticCompositionLocalOf<StartOpening?> { null }

@Composable
fun isCovered() = LocalOpening.current?.over == false

@Composable
fun OpeningCover(opening: StartOpening) {
    if (opening.over) return
    LoafOpening(
        width = 220.dp,
        reduced = LocalReduced.current,
        skip = opening.hurries,
        modifier = Modifier.pointerInput(opening) { detectTapGestures(onPress = { opening.hurry() }) },
        before = { withTimeoutOrNull(StartOpening.UNTOLD_MS) { snapshotFlow { opening.seen }.first { it } } },
        done = opening::end,
    )
}
