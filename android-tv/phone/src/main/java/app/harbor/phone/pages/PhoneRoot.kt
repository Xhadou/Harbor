package app.harbor.phone.pages

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import app.harbor.core.base.Words
import app.harbor.phone.base.BarDesk
import app.harbor.phone.base.LocalBarDesk
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Way
import app.harbor.phone.look.AskLayer
import app.harbor.phone.look.HarborTheme
import app.harbor.phone.look.LocalPageWidth
import app.harbor.phone.look.LocalReduced
import app.harbor.phone.look.MenuStage
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Theme

@Composable
fun PhoneRoot() = Harbor(remember { Way() }) { MainTabs() }

/** What every page stands in: the look, the language's side, the page's width, menus and questions. */
@Composable
fun Harbor(way: Way, content: @Composable BoxScope.() -> Unit) {
    val words by Words.shown.collectAsState()
    val context = LocalContext.current
    HarborTheme(rightToLeft = words.language == "ar") {
        BoxWithConstraints(Modifier.fillMaxSize().background(Theme.canvas)) {
            CompositionLocalProvider(
                LocalWay provides way, LocalBarDesk provides remember { BarDesk() }, LocalPageWidth provides maxWidth, LocalReduced provides remember { Motion.reduced(context) },
            ) {
                // The words are read as they are drawn: in another language everything is drawn anew.
                key(words) { MenuStage(Modifier.fillMaxSize(), content) }
                AskLayer()
            }
        }
    }
}
