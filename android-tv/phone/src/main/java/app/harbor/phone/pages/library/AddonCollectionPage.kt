package app.harbor.phone.pages.library

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.look.Banner
import app.harbor.phone.look.Failed
import app.harbor.phone.look.Failure
import app.harbor.phone.look.LocalPageWidth
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.bold
import app.harbor.phone.look.medium
import app.harbor.phone.look.titleWall
import app.harbor.phone.look.wallAcross
import app.harbor.phone.pages.PageFrame
import app.harbor.tv.Meta
import kotlinx.coroutines.CancellationException

/** One of an addon's own collections: the titles in it. Where its addon knows of none, it is an ordinary title after all. */
@Composable
fun AddonCollectionPage(title: Meta) {
    val desk = LocalLibraryDesk.current
    val way = LocalWay.current
    var members by remember(title.id) { mutableStateOf<AddonMembers?>(null) }
    var failed by remember(title.id) { mutableStateOf(false) }
    var tries by remember { mutableStateOf(0) }
    LaunchedEffect(desk, title.id, tries) {
        if (desk == null || members != null) return@LaunchedEffect
        failed = false
        try {
            members = desk.members(title) ?: run {
                way.turn(Page.AddonCollection(title), Page.Title(title))
                AddonMembers(emptyList())
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            failed = true
        }
    }
    val tall = min(440.dp, LocalPageWidth.current * 0.95f)
    val across = wallAcross()
    val here = members
    PageFrame(title.name, art = true, until = tall - 160.dp, spacing = 0.dp) {
        item("head") {
            Banner(here?.art ?: title.background, tall, Modifier.padding(bottom = 22.dp), or = title.poster) {
                Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
                    Text(title.name, Modifier.semantics { heading() }, style = Type.largeTitle.bold, textAlign = TextAlign.Center, maxLines = 3, overflow = TextOverflow.Ellipsis)
                    Text(here?.let { titleCount(it.titles.size) } ?: " ", color = Theme.ink.copy(alpha = 0.72f), style = Type.subheadline.medium)
                }
            }
        }
        (here?.story ?: title.description)?.takeIf { it.isNotBlank() }?.let { words -> item("story") { Story(words, Modifier.padding(bottom = 22.dp)) } }
        when {
            failed -> item("failed") { Failed(Failure.Unreachable) { tries++ } }
            here != null && here.titles.isEmpty() -> item("empty") { Nothing("rectangle.stack", tr("No titles found in this collection.")) }
            else -> titleWall("members", here?.titles.orEmpty(), across, going = here == null)
        }
    }
}
