package app.harbor.phone.pages.settings

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import app.harbor.phone.base.SettingsOpening
import app.harbor.phone.look.*

/** Settings as a page of its own, which comes in from the end side over the tabs and leaves there again. */
@Composable
fun SettingsCover(opening: SettingsOpening?) {
    // What was last shown, so the page isn't empty while it goes.
    var last by remember { mutableStateOf(opening) }
    if (opening != null && last != opening) last = opening
    val turns = if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1 else 1
    AnimatedVisibility(
        opening != null,
        enter = slideInHorizontally(Motion.quick.spec()) { turns * it },
        exit = slideOutHorizontally(Motion.quick.spec()) { turns * it },
        label = "settings",
    ) {
        val shown = last ?: return@AnimatedVisibility
        // Nothing under it is to be touched through it.
        Box(Modifier.fillMaxSize().background(Color.Black).pointerInput(Unit) { detectTapGestures { } }) {
            CompositionLocalProvider(LocalContentColor provides Theme.ink, LocalBarRoom provides 16.dp) { SettingsSheet(shown) }
            SaysLayer(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = 12.dp))
        }
    }
}
