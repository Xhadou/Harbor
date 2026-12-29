package app.harbor.phone.pages.player

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import app.harbor.core.base.tr
import app.harbor.phone.look.RoundButton
import app.harbor.tv.Screen

/** Over everything while a film is on. */
@Composable
fun PlayerPage(request: Screen.Play, close: () -> Unit) =
    Box(Modifier.fillMaxSize().background(Color.Black).safeDrawingPadding()) { RoundButton("xmark", tr("Close"), go = close) }
