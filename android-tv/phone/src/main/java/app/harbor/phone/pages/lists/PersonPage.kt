package app.harbor.phone.pages.lists

import app.harbor.phone.look.press
import app.harbor.phone.look.glass
import app.harbor.phone.base.Page
import app.harbor.phone.base.LocalWay
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.layout.heightIn
import app.harbor.phone.look.bold
import app.harbor.phone.look.medium
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.library.Days
import app.harbor.core.library.FilmographySort
import app.harbor.core.library.PersonCredit
import app.harbor.core.library.PersonState
import app.harbor.phone.base.PersonRef
import app.harbor.phone.look.Banner
import app.harbor.phone.look.CardSize
import app.harbor.phone.look.Failed
import app.harbor.phone.look.Failure
import app.harbor.phone.look.LocalPageWidth
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.PosterCard
import app.harbor.phone.look.Shelf
import app.harbor.phone.look.ShelfWaiting
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.title.LocalTitles
import app.harbor.phone.pages.title.PeopleShelf
import app.harbor.phone.pages.title.StoryPart
import app.harbor.phone.pages.title.TitleLine

@Composable
fun PersonPage(person: PersonRef) {
    val desk = LocalTitles.current
    val way = LocalWay.current
    val scope = rememberCoroutineScope()
    val model = remember(person.number, desk) { desk.person(scope, person.number.toInt()) }
    val state = model?.state?.collectAsState()?.value ?: PersonState(loading = false, missing = true)
    LaunchedEffect(model) { model?.load() }
    val page = state.page
    val name = page?.name ?: person.name
    val photo = page?.photo ?: person.photo
    val width = LocalPageWidth.current
    val tall = if (photo == null) 300.dp else min(620.dp, width * 1.4f)

    val honours = rememberHonours(name)

    PageFrame(name, art = true, until = tall - 190.dp) {
        item("head") {
            Banner(photo ?: page?.backdrop, tall, before = person.photo) {
                Column(Modifier.align(Alignment.BottomCenter).padding(horizontal = Theme.inset).widthIn(max = 520.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                    if (photo == null) Symbol("person.fill", Modifier.padding(bottom = 8.dp), 68.dp, Theme.inkSubtle)
                    Text(name, Modifier.semantics { heading() }, style = Type.largeTitle.bold, textAlign = TextAlign.Center, maxLines = 3, overflow = TextOverflow.Ellipsis)
                    val born = page?.born?.let { b -> Days.long(b) }
                    val died = page?.died?.let { d -> Days.long(d) }
                    val facts = listOfNotNull(
                        born?.let { if (died != null) "$it – $died" else tr("Born {date}", "date" to it) },
                        page?.place,
                    ).filter { it.isNotBlank() }
                    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        val line = Type.subheadline.medium
                        Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(page?.department?.let { Words.current.text(it) } ?: person.note ?: " ", color = Color.White.copy(alpha = 0.72f), style = line)
                            state.rank?.let { n ->
                                Text("·", color = Color.White.copy(alpha = 0.72f), style = line)
                                // The hundred most popular of their trade.
                                Text(tr("Top {n}", "n" to n), Modifier.press { way.open(Page.People) }.heightIn(min = 48.dp).wrapContentHeight(), style = line)
                            }
                        }
                        facts.forEach { Text(it, color = Color.White.copy(alpha = 0.72f), style = Type.subheadline.medium, textAlign = TextAlign.Center) }
                    }
                }
            }
        }
        when {
            state.loading -> items(2, { "wait$it" }) { ShelfWaiting(null) }
            state.failed -> item("failed") { Failed(Failure.Unreachable) { model?.load() } }
            page == null -> item("missing") { Nothing("film.stack", tr("No filmography on record.")) }
            else -> {
                page.bio?.takeIf { it.isNotBlank() }?.let { bio -> item("bio") { StoryPart(bio) } }
                if (honours.isNotEmpty()) item("awards") { Honours(honours, name) }
                if (page.knownFor.isNotEmpty()) item("known") { Credits("known ${person.number}", tr("Known For"), page.knownFor) }
                if (page.topPerformances.isNotEmpty()) item("best") { Credits("best ${person.number}", tr("Top Performances"), page.topPerformances) }
                if (state.others.isNotEmpty()) item("with") {
                    PeopleShelf(tr("Often works with"), state.others.map { PersonRef(it.id.toLong(), it.name, it.photo, it.role?.label) }, "with ${person.number}")
                }
                val work = state.filmography
                if (work != null && work.total > 0) {
                    item("filmography") {
                        Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                                Text(tr("Filmography"), Modifier.semantics { heading() }, style = Type.title2.bold)
                                state.seen?.let { Text(tr("Seen {n} of {total} films", "n" to it.first, "total" to it.second), color = Theme.inkMuted, style = Type.footnote) }
                            }
                            MenuButton({
                                FilmographySort.entries.map { s -> MenuItem.Deed(s.label, on = s == state.sort) { model?.sort(s) } } + MenuItem.Line +
                                    listOf(0.0, 6.0, 7.0, 7.5, 8.0).map { r ->
                                        val words = if (r == 0.0) tr("Any rating") else tr("Rated {r}+", "r" to if (r % 1 == 0.0) r.toInt().toString() else r.toString())
                                        MenuItem.Deed(words, on = r == state.minRating) { model?.minRating(r) }
                                    }
                            }, tr("Sort"), Modifier.size(48.dp).glass(CircleShape)) { Symbol("line.3.horizontal.decrease", size = 23.dp) }
                        }
                    }
                    if (work.shown == 0) item("none") {
                        Nothing("star", tr("No titles clear that rating."), text = tr("Pick a lower one to see more."), action = tr("Any rating")) { model?.minRating(0.0) }
                    }
                    work.sections.forEach { s ->
                        item("group ${s.group.name}") { Credits("${s.group.name} ${person.number}", "${s.group.title} · ${s.credits.size}", s.credits) }
                    }
                } else if (page.knownFor.isEmpty()) item("empty") { Nothing("film.stack", tr("No filmography on record."), text = tr("TMDB lists nothing for them yet.")) }
            }
        }
    }
}

@Composable
private fun Credits(row: String, title: String, credits: List<PersonCredit>) {
    val card = CardSize.poster(LocalPageWidth.current)
    Shelf(title, credits, { it.id }) { _, c ->
        Column(Modifier.width(card), Arrangement.spacedBy(6.dp)) {
            PosterCard(c.meta, row, width = card)
            Text(c.role.orEmpty(), color = Theme.inkMuted, style = Type.caption, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}
