package app.harbor.tv

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import androidx.tv.material3.darkColorScheme

val LocalFx = staticCompositionLocalOf { fxFor(Tier.LITE) }

object H {
    val bg = Color(0xFF0A0B0C)
    val surface = Color(0xFF16181B)
    val surfaceHi = Color(0xFF22252A)
    val text = Color(0xFFF2F3F5)
    val dim = Color(0xFF8E939C)
    val light = Color(0xFFF4F5F7)
    val onLight = Color(0xFF0A0B0C)
    val title = TextStyle(fontFamily = FontFamily.Serif, fontWeight = FontWeight.Bold, fontSize = 40.sp, color = text)
    val body = TextStyle(fontSize = 15.sp, color = dim, lineHeight = 22.sp)
    val label = TextStyle(fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = text)
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun HarborTheme(content: @Composable () -> Unit) {
    val fx = Device.profile?.fx ?: fxFor(Tier.LITE)
    CompositionLocalProvider(LocalFx provides fx) {
        MaterialTheme(colorScheme = darkColorScheme(background = H.bg, surface = H.surface, onSurface = H.text)) {
            Box(Modifier.fillMaxSize().background(H.bg)) { content() }
        }
    }
}

/** A button that fills light when focused, like the selected row in Harbor on the Mac. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun FocusButton(label: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val scale by animateFloatAsState(if (focused) 1f + (fx.lift - 1f) * 0.6f else 1f, tween(fx.liftMs), label = "btn")
    Box(
        modifier
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .clip(RoundedCornerShape(12.dp))
            .background(if (focused) H.light else H.surfaceHi)
            .onFocusChanged { focused = it.isFocused }
            .clickable(onClick = onClick)
            .padding(horizontal = 24.dp, vertical = 12.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(label, style = H.label.copy(color = if (focused) H.onLight else H.text))
    }
}
