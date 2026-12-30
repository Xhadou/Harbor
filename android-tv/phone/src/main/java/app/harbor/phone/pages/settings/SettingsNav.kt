package app.harbor.phone.pages.settings

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf

/** Where in Settings someone is: the pages one inside another, and the row a search led to. */
class SettingsNav {
    var path by mutableStateOf<List<Stop>>(emptyList())
        private set
    /** Whether the last change went further in, or back out: the way the pages slide. */
    var forward = true
        private set
    /** The row a search led to, lit for a moment. */
    var found by mutableStateOf<String?>(null)
    /** Bumped where a change doesn't tell of itself (whose key a profile uses), so pages read again. */
    var turn by mutableIntStateOf(0)

    fun push(stop: Stop) { forward = true; path = path + stop }
    fun back() { if (path.isNotEmpty()) { forward = false; path = path.dropLast(1) } }
    /** Back from `page`, as when what was asked for on it is done. Left already, nothing else is closed in its place. */
    fun back(page: Stop?) { if (path.lastOrNull() == page) back() }
    fun go(way: List<Stop>) { forward = true; path = way }
}

/** How a page inside Settings, another part's too, opens the next and goes back. */
val LocalSettingsNav = staticCompositionLocalOf { SettingsNav() }

/** The page that is drawn, which while pages slide isn't always the one `nav` is at. */
val LocalStop = staticCompositionLocalOf<Stop?> { null }
