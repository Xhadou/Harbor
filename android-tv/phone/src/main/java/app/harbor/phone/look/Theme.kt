package app.harbor.phone.look

import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.IndicationNodeFactory
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.node.DelegatableNode
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp

/** Colours and measures, the iPhone's number for number. Text sizes are in [Type]. */
object Theme {
    val canvas = Color.Black
    /** What lies on the page: a sheet, a card. */
    val ground = Color(0.11f, 0.11f, 0.11f)
    /** A card on the page; on a sheet, which is as light as that itself, one step more. */
    val surface: Color @Composable @ReadOnlyComposable get() = if (LocalOnSheet.current) Color(0.172f, 0.172f, 0.176f) else ground
    val elevated: Color @Composable @ReadOnlyComposable get() = if (LocalOnSheet.current) Color(0.24f, 0.24f, 0.245f) else Color(0.16f, 0.16f, 0.16f)
    val ink = Color.White
    val inkMuted = Color.White.copy(alpha = 0.64f)
    val inkSubtle = Color.White.copy(alpha = 0.42f)
    val danger = Color(0xFFFF6961)
    /** A switch that is on: Harbor has no accent, and the knob is white. */
    val on = Color(0.5f, 0.5f, 0.5f)

    /** From the screen's edge to what is on a page. */
    val inset = 20.dp
    val gap = 12.dp
    /** Between one row of a page and the next. */
    val rows = 32.dp
    val card = 14.dp
    val poster = 12.dp

    val cardShape = RoundedCornerShape(card)
    val posterShape = RoundedCornerShape(poster)
}

/** "#rrggbb" as the roster stores a profile's colour. */
fun cssColor(css: String): Color = Color(0xFF000000 or (css.trim(' ', '#').toLongOrNull(16)?.and(0xFFFFFF) ?: 0x888888))

/** The width of the page: cards take their size from it, so a row always shows part of the next card. */
val LocalPageWidth = compositionLocalOf<Dp> { 360.dp }

/** What the bar covers at a page's lower end, with the system's own bar: a page ends that much below its last line. */
val LocalBarRoom = compositionLocalOf<Dp> { 0.dp }

/** Text is set so large that what stands beside each other goes under each other (the iPhone's accessibility sizes). */
val bigText: Boolean @Composable @ReadOnlyComposable get() = LocalDensity.current.fontScale >= 1.5f

/** Around everything the app draws, and around every sheet's own window. */
@Composable
fun HarborTheme(rightToLeft: Boolean = false, content: @Composable () -> Unit) {
    val colors = darkColorScheme(
        primary = Theme.ink, onPrimary = Color.Black, background = Theme.canvas, onBackground = Theme.ink,
        surface = Theme.surface, onSurface = Theme.ink, surfaceContainer = Theme.elevated, onSurfaceVariant = Theme.inkMuted,
        secondary = Theme.ink, tertiary = Theme.ink, error = Theme.danger, outline = Theme.inkSubtle,
    )
    MaterialTheme(colorScheme = colors) {
        CompositionLocalProvider(
            LocalContentColor provides Theme.ink,
            LocalTextStyle provides Type.body,
            // What is pressed sinks (`sinks`); nothing flashes grey.
            LocalIndication provides NoIndication,
            LocalLayoutDirection provides if (rightToLeft) LayoutDirection.Rtl else LayoutDirection.Ltr,
            content = content,
        )
    }
}

private object NoIndication : IndicationNodeFactory {
    override fun create(interactionSource: InteractionSource): DelegatableNode = object : Modifier.Node() {}
    override fun equals(other: Any?) = other === this
    override fun hashCode() = 7
}

/** What is drawn stands on a sheet, not on the page. */
val LocalOnSheet = compositionLocalOf { false }
