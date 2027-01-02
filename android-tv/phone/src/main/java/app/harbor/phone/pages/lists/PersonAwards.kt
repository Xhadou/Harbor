package app.harbor.phone.pages.lists

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.browse.Awards
import app.harbor.core.browse.PersonAward
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.look.Detents
import app.harbor.phone.look.HarborSheet
import app.harbor.phone.look.LazyColumn
import app.harbor.phone.look.SheetHead
import app.harbor.phone.look.ShelfHead
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold
import app.harbor.phone.pages.discover.LocalBrowseDesk
import app.harbor.phone.pages.title.LocalTitles
import app.harbor.phone.pages.title.MoreRow
import app.harbor.phone.pages.title.TitleLine
import app.harbor.tv.Meta

/** What a person won and was put up for, by prize; nothing for a child. */
@Composable
internal fun rememberHonours(name: String): List<PersonAward> {
    val kid = LocalTitles.current.kid
    val lists = LocalBrowseDesk.current.lists
    val history = remember(lists) { lists?.let(::Awards) }
    val won by produceState(emptyList<PersonAward>(), history, name, kid) { value = if (kid) emptyList() else history?.of(name).orEmpty() }
    return won
}

private fun honourCount(a: PersonAward): String = TitleLine.joined(
    if (a.wins > 0) tr("{n} wins", "n" to a.wins) else null,
    if (a.nominations == 1) tr("{n} nom", "n" to 1) else if (a.nominations > 0) tr("{n} noms", "n" to a.nominations) else null,
)

/** The prizes as rows, and over the page what was won of the one pressed. */
@Composable
internal fun Honours(awards: List<PersonAward>, person: String) {
    var honour by remember { mutableStateOf<PersonAward?>(null) }
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        ShelfHead(tr("Awards & Recognition"))
        awards.forEach { a -> MoreRow(Words.current.text(a.award.title), honourCount(a), Modifier.padding(horizontal = Theme.inset), mark = a.award) { honour = a } }
    }
    HonourSheet(honour, person) { honour = null }
}

/** What they won of one prize, year by year. */
@Composable
private fun HonourSheet(award: PersonAward?, person: String, close: () -> Unit) {
    val way = LocalWay.current
    HarborSheet(award, close, Detents.Half) { a ->
        SheetHead(Words.current.text(a.award.title), close)
        LazyColumn(Modifier.fillMaxWidth()) {
            items(a.entries.size) { i ->
                val e = a.entries[i]
                val film = work(e, person)
                Row(
                    Modifier.fillMaxWidth().then(if (film == null) Modifier else Modifier.press { close(); way.open(film, null) })
                        .heightIn(min = 48.dp).padding(horizontal = Theme.inset, vertical = 8.dp),
                    Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
                ) {
                    Text("${e.year}", color = Theme.inkMuted, style = Type.body)
                    Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                        e.work?.takeIf { it != person }?.let { Text(it, style = Type.body.semibold) }
                        Text(Words.current.text(e.category), color = Theme.inkMuted, style = Type.subheadline)
                    }
                    Text(if (e.won) tr("Won") else tr("Nominated"), color = if (e.won) Theme.ink else Theme.inkMuted, style = Type.subheadline)
                }
            }
            item {
                Text(tr("View all"), Modifier.fillMaxWidth().press { close(); way.open(Page.Prize(a.award), null) }.heightIn(min = 48.dp).padding(horizontal = Theme.inset, vertical = 13.dp), style = Type.body)
            }
        }
    }
}

private fun work(e: PersonAward.Entry, person: String): Meta? {
    val name = e.work?.takeIf { it != person } ?: return null
    val id = e.imdb?.takeIf { it.startsWith("tt") } ?: return null
    return Meta(id = id, type = if (Awards.namesSeries(e.category)) "series" else "movie", name = name, poster = "https://images.metahub.space/poster/small/$id/img", releaseInfo = "${e.year}")
}
