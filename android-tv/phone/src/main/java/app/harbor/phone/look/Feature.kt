package app.harbor.phone.look

import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.phone.base.CardPicture
import app.harbor.phone.base.DeckSource
import app.harbor.phone.base.forViewer
import app.harbor.phone.base.LocalCardDesk
import app.harbor.phone.base.LocalWay
import app.harbor.tv.Meta

/** All of the row above, where its name isn't where somebody looks for it. */
@Composable
fun SeeAllButton(title: String, modifier: Modifier = Modifier, go: () -> Unit) = Box(
    modifier.fillMaxWidth().padding(horizontal = Theme.inset).press(go = go).background(Theme.surface, Theme.cardShape).heightIn(min = 46.dp).padding(horizontal = 14.dp),
    Alignment.Center,
) {
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(tr("See all {name}", "name" to title), Modifier.weight(1f, fill = false), style = Type.subheadline.bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Symbol("chevron.forward", size = 18.dp)
    }
}

/** One title shown large: its picture, what it is, and the two things to do with it. [row]: where it stands, for the page to grow out of this very card. */
@Composable
fun FeatureCard(title: Meta, row: String, modifier: Modifier = Modifier, deck: DeckSource? = null) {
    val desk = LocalCardDesk.current
    val way = LocalWay.current
    val feel = LocalHapticFeedback.current
    val source = "$row|${title.id}"
    val width = LocalPageWidth.current - Theme.inset * 2
    val shape = RoundedCornerShape(20.dp)
    val press = remember { MutableInteractionSource() }
    Column(modifier.padding(horizontal = Theme.inset).fillMaxWidth().growsPage(source, 20.dp).clip(shape).background(Theme.surface)) {
        Column(Modifier.fillMaxWidth().sinks(press).holdMenu(press, items = { titleMenu(title, desk) }) {
            val deals = deck?.forViewer(desk.kid)
            if (deals == null || !way.deals(deals, title.id)) way.open(title, source)
        }) {
            Art(wideArt(title), width, Modifier.size(width, width * 0.56f).opensCard(title, deck?.forViewer(desk.kid), CardPicture.Wide), or = title.background, without = title.name)
            Column(Modifier.fillMaxWidth().padding(start = 14.dp, end = 14.dp, top = 12.dp), Arrangement.spacedBy(4.dp)) {
                Text(title.name, style = Type.title3.bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                val facts = listOfNotNull(
                    if (title.isMovie) tr("Movie") else tr("TV show"), title.releaseInfo?.let(LineWords::years)?.ifEmpty { null },
                    title.genres.firstOrNull()?.let { Words.current.text(it) }, title.imdbRating?.let { "★ $it" },
                ).joinToString(" · ")
                Text(facts, color = Theme.inkMuted, style = Type.footnote, maxLines = 1, overflow = TextOverflow.Ellipsis)
                title.description?.takeIf { it.isNotEmpty() && !bigText }?.let { Text(it, color = Theme.inkMuted, style = Type.footnote, maxLines = 2, overflow = TextOverflow.Ellipsis) }
            }
        }
        Row(Modifier.padding(14.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            MainButton(desk.playWord(title), symbol = "play.fill", wide = false) { desk.play(title) }
            if (!desk.kid) {
                val saved = desk.isSaved(title)
                RoundButton(if (saved) "checkmark" else "plus", if (saved) tr("Remove from watchlist") else tr("Add to watchlist")) { feel.performHapticFeedback(HapticFeedbackType.TextHandleMove); desk.save(title, !saved) }
            }
        }
    }
}
