package app.harbor.phone.pages

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.lerp
import androidx.compose.ui.unit.sp
import app.harbor.core.base.tr
import app.harbor.phone.base.BarDesk
import app.harbor.phone.base.PhoneTab
import app.harbor.phone.look.LocalPageWidth
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.glass
import app.harbor.phone.look.here
import app.harbor.phone.look.pill
import app.harbor.phone.look.semibold
import app.harbor.phone.look.sinks

private val PhoneTab.symbol: String get() = when (this) {
    PhoneTab.Home -> "house.fill"; PhoneTab.Discover -> "safari.fill"; PhoneTab.Library -> "square.stack.fill"; PhoneTab.Search -> "magnifyingglass"
}
private val PhoneTab.words: String get() = when (this) {
    PhoneTab.Home -> tr("nav.home"); PhoneTab.Discover -> tr("nav.discover"); PhoneTab.Library -> tr("Library"); PhoneTab.Search -> tr("Search")
}

/** Search stands apart in glass of its own; false: it is the last of the tabs, in their glass. */
private const val SEARCH_APART = true

object BarSize {
    val high = 62.dp
    val shrunk = 50.dp
    val apart = 8.dp

    /** From the screen's lower edge to the bar: over Android's own buttons, or beside its line. */
    @Composable
    fun foot(): Dp = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding().let { if (it > 30.dp) it + 6.dp else maxOf(it, 21.dp) }
}

/** Dark behind Android's own three buttons, which would stand in the page's words. The line of the gestures needs none. */
@Composable
fun ButtonsShade(modifier: Modifier = Modifier) {
    val high = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    if (high > 30.dp) Box(modifier.fillMaxWidth().height(high + 28.dp).background(Brush.verticalGradient(0f to Color.Transparent, 0.45f to Color.Black.copy(alpha = 0.82f), 1f to Color.Black.copy(alpha = 0.94f))))
}

/** The floating bar: the tabs in one piece of glass and Search in its own. Shrunk, only the open tab's symbol and Search's are there. */
@Composable
fun PhoneBar(tab: PhoneTab, desk: BarDesk, modifier: Modifier = Modifier, tabs: Set<PhoneTab> = PhoneTab.entries.toSet(), press: (PhoneTab, Boolean) -> Unit) {
    val small by animateFloatAsState(if (desk.shrunk) 1f else 0f, Motion.open.here(), label = "bar")
    val apart = SEARCH_APART && PhoneTab.Search in tabs
    val beside = tabs.filter { !apart || it != PhoneTab.Search }.sorted()
    val whole = LocalPageWidth.current - Theme.inset * 2 - if (apart) BarSize.high + BarSize.apart else 0.dp
    val high = lerp(BarSize.high, BarSize.shrunk, small)
    val wide = lerp(whole, BarSize.shrunk, small)
    val each = whole / beside.size
    // With Search open the tabs' glass keeps the first one's symbol when it is shrunk.
    val open = beside.indexOf(tab).coerceAtLeast(0)
    val lit by animateFloatAsState(open.toFloat(), Motion.quick.here(), label = "tab")
    val litThere by animateFloatAsState(if (apart && tab == PhoneTab.Search) 0f else 1f, Motion.quick.here(), label = "lit")
    Box(modifier.fillMaxWidth().padding(horizontal = Theme.inset).height(high)) {
        Box(Modifier.size(wide, high).glass(pill).background(Color.Transparent, pill)) {
            // The lit field under the open tab.
            Box(Modifier.offset(x = lerp(each * lit, 0.dp, small)).size(lerp(each, wide, small), high).padding(4.dp).alpha(litThere * (1 - small)).background(Color.White.copy(alpha = 0.14f), pill))
            beside.forEachIndexed { i, t ->
                val stays = i == open
                if (stays || small < 1f) TabButton(t, t == tab, 1 - small, Modifier.offset(x = lerp(each * i, 0.dp, if (stays) small else 0f)).width(lerp(each, wide, if (stays) small else 0f)).alpha(if (stays) 1f else 1 - small)) { press(t, desk.shrunk) }
            }
        }
        if (apart) Box(Modifier.align(Alignment.CenterEnd).size(high).glass(pill)) {
            Box(Modifier.fillMaxSize().padding(4.dp).alpha(1 - litThere).background(Color.White.copy(alpha = 0.14f), pill))
            TabButton(PhoneTab.Search, tab == PhoneTab.Search, 0f, Modifier.fillMaxSize()) { press(PhoneTab.Search, desk.shrunk) }
        }
    }
}

/** `named`: how much of its name is to be seen. */
@Composable
private fun TabButton(tab: PhoneTab, on: Boolean, named: Float, modifier: Modifier, go: () -> Unit) {
    val source = remember { MutableInteractionSource() }
    // As on the iPhone the bar's own words don't grow with the font size: there is no room for them to. TalkBack has them.
    val words = with(LocalDensity.current) { (11.sp.value / fontScale.coerceAtLeast(1f) * fontScale.coerceAtMost(1.2f)).sp }
    Column(
        modifier.fillMaxHeight().sinks(source, 0.94f).selectable(on, source, null, role = Role.Tab, onClick = go).semantics { contentDescription = tab.words },
        Arrangement.Center, Alignment.CenterHorizontally,
    ) {
        Symbol(tab.symbol, size = 27.dp)
        if (named > 0.02f) Box(Modifier.height(15.dp * named).alpha(named).clearAndSetSemantics { }) {
            BasicText(tab.words, style = Type.caption2.semibold.copy(color = Theme.ink, fontSize = words), maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}
