package app.harbor.phone.pages.player

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import app.harbor.phone.player.AppFilmHost
import app.harbor.tv.Screen

/** Who answers for the films, and what other parts put into the player: given around the tabs once somebody is signed in. */
val LocalFilmHost = staticCompositionLocalOf<AppFilmHost?> { null }
val LocalPlayerSlots = staticCompositionLocalOf { PlayerSlots() }

/** Over everything while a film is on. */
@Composable
fun PlayerPage(request: Screen.Play, close: () -> Unit) {
    val host = LocalFilmHost.current ?: return LaunchedEffect(request) { close() }
    PlayerPage(remember(request) { host.request(request) }, host, LocalPlayerSlots.current, close)
}
