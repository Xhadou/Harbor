package app.harbor.phone.pages.title

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.titles.TitleState
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.base.PersonRef
import app.harbor.phone.look.Art
import app.harbor.phone.look.Shelf
import app.harbor.phone.look.ShelfHead
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.bigText
import app.harbor.phone.look.growsPage
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold
import app.harbor.tv.CastMember

internal fun refs(cast: List<CastMember>) = cast.map { PersonRef(it.id ?: 0, it.name, it.photo, it.character.takeIf { c -> c.isNotBlank() }) }

@Composable
internal fun CastPart(state: TitleState) {
    val people = refs(state.extras?.cast.orEmpty())
    val first = people.firstOrNull() ?: return
    if (first.number == 0L) {
        // Only their names are known.
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            ShelfHead(tr("Cast"))
            Text(people.joinToString(" · ") { it.name }, Modifier.padding(horizontal = Theme.inset), Theme.inkMuted, style = Type.subheadline)
        }
    } else PeopleShelf(tr("Cast"), people, "cast ${state.meta.id}")
}

@Composable
internal fun PeopleShelf(title: String, people: List<PersonRef>, row: String) {
    val way = LocalWay.current
    Shelf(title, people.withIndex().toList(), { it.index }) { _, (_, p) ->
        Box(
            Modifier.press(enabled = p.number != 0L) { way.open(Page.Person(p), "$row|${p.number}") }
                .clearAndSetSemantics { contentDescription = TitleLine.joined(p.name, p.note) },
        ) { Portrait(p.name, p.note, p.photo, grows = "$row|${p.number}") }
    }
}

@Composable
internal fun PortraitArt(name: String, photo: String?, width: Dp, modifier: Modifier = Modifier) {
    Box(modifier.size(width, width * 1.5f).clip(Theme.posterShape).background(Theme.surface), Alignment.Center) {
        if (photo == null) Symbol("person.fill", size = width * 0.34f, tint = Theme.inkSubtle)
        else Art(photo, width * 1.5f, Modifier.fillMaxSize(), keeps = Alignment.TopCenter, without = name)
    }
}

@Composable
internal fun Portrait(name: String, note: String?, photo: String?, grows: String? = null) {
    // It goes with the words under it, up to a point.
    val width = (104 * LocalDensity.current.fontScale).coerceIn(104f, 150f).dp
    Column(Modifier.width(width), Arrangement.spacedBy(6.dp)) {
        PortraitArt(name, photo, width, if (grows != null) Modifier.growsPage(grows) else Modifier)
        Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
            val lines = if (bigText) 2 else 1
            Text(name, style = Type.footnote.semibold, maxLines = lines, overflow = TextOverflow.Ellipsis)
            Text(note.orEmpty(), color = Theme.inkMuted, style = Type.caption, maxLines = lines, overflow = TextOverflow.Ellipsis)
        }
    }
}
