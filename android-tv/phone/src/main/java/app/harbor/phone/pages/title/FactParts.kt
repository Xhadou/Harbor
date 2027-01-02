package app.harbor.phone.pages.title

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import app.harbor.core.titles.Adaptation
import app.harbor.core.titles.EpisodeText
import app.harbor.core.titles.FactLink
import app.harbor.core.titles.TitleFacts
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.base.PersonRef
import app.harbor.phone.look.Art
import app.harbor.phone.look.LazyColumn
import app.harbor.phone.look.LocalBarRoom
import app.harbor.phone.look.SheetHead
import app.harbor.phone.look.Shelf
import app.harbor.phone.look.ShelfHead
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.bigText
import app.harbor.phone.look.growsPage
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold
import java.text.NumberFormat
import java.util.Locale

/** Somebody of the crew and what each did. */
data class CrewMember(val number: Int, val name: String, val photo: String?, val roles: List<String>) {
    val id: String get() = if (number > 0) "$number" else name

    companion object {
        /** In the order they stand in, and what one of them is called. */
        private val jobs = listOf(
            listOf("Director", "Directors") to trKey("Director"), listOf("Creator", "Creators") to trKey("Creator"), listOf("Writer", "Writers") to trKey("Writer"),
            listOf("Cinematography") to trKey("Camera"), listOf("Music") to trKey("Music"), listOf("Editor", "Editors") to trKey("Editor"), listOf("Producers") to trKey("Producer"),
        )

        /** Each of them once: who made it first, those who pay for it last. */
        fun all(credits: List<TitleFacts.Credit>): List<CrewMember> {
            val out = LinkedHashMap<String, CrewMember>()
            for ((labels, role) in jobs) for (p in credits.filter { it.label in labels }.flatMap { it.people }) {
                val new = CrewMember(p.number, p.name, p.photo, listOf(role))
                out[new.id] = out[new.id]?.let { it.copy(roles = it.roles + role) } ?: new
            }
            return out.values.toList()
        }
    }
}

/** One of the few facts that stand on the page. [opens]: the titles of the one thing it names. */
data class FactTile(val label: String, val value: String, val opens: FactLink? = null) {
    companion object {
        fun all(lines: List<TitleFacts.Line>, film: Boolean): List<FactTile> {
            val wanted = if (film) listOf("Studio", "Country", "Original language", "Status") else listOf("Networks", "Seasons", "Original language", "Status", "Studio", "Country")
            return wanted.mapNotNull { label -> lines.firstOrNull { it.label == label } }.take(4).mapNotNull(::of)
        }

        private fun of(line: TitleFacts.Line): FactTile? {
            val links = (line.value as? TitleFacts.Value.Links)?.links ?: return said(line)?.let { FactTile(Words.current.text(line.label), it) }
            val one = links.singleOrNull()
            val label = when {
                line.label == "Original language" -> tr("Language")
                line.label == "Networks" && one != null -> tr("Network")
                else -> Words.current.text(line.label)
            }
            val first = links.firstOrNull() ?: return null
            val value = when {
                one != null -> shown(one)
                first.kind == FactLink.Kind.country -> links.joinToString(" · ") { if (it.id == "GB") "UK" else it.id }
                else -> "${shown(first)} +${links.size - 1}"
            }
            return FactTile(label, value, one)
        }
    }
}

/** Shows on the black page and on the grey of a title's card alike. */
private val raised = Color.White.copy(alpha = 0.08f)

@Composable
internal fun CrewPart(crew: List<CrewMember>, row: String) {
    val way = LocalWay.current
    val kid = LocalTitles.current.kid
    // It goes with the words under it, up to a point.
    val width = (88 * LocalDensity.current.fontScale).coerceIn(88f, 130f).dp
    Shelf(tr("Crew"), crew, { it.id }) { _, m ->
        val from = "$row|${m.id}"
        Column(
            Modifier.width(width).press(enabled = m.number > 0 && !kid) { way.open(Page.Person(PersonRef(m.number.toLong(), m.name, m.photo)), from) },
            Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally,
        ) {
            Box(Modifier.growsPage(from, 36.dp).size(72.dp).clip(CircleShape).background(raised), Alignment.Center) {
                // Art has a grey of its own for a missing picture, which is the card's.
                if (m.photo == null) Symbol("person.fill", size = 28.dp, tint = Theme.inkSubtle)
                else Art(m.photo, 72.dp, Modifier.fillMaxSize(), keeps = Alignment.TopCenter, without = m.name)
            }
            Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(2.dp), Alignment.CenterHorizontally) {
                Text(m.name, style = Type.footnote.semibold, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(m.roles.joinToString(", ") { Words.current.text(it) }, color = Theme.inkMuted, style = Type.caption, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

/** A few facts as tiles, what it is based on, and the way to all the rest. */
@Composable
internal fun FactsPart(tiles: List<FactTile>, source: Adaptation?, kind: String, all: () -> Unit) {
    val desk = LocalTitles.current
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        ShelfHead(tr("Details"))
        Column(Modifier.padding(horizontal = Theme.inset), Arrangement.spacedBy(10.dp)) {
            val side = if (bigText) 1 else 2
            tiles.chunked(side).forEach { row ->
                Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), Arrangement.spacedBy(10.dp)) {
                    row.forEach { t ->
                        val opens = t.opens?.takeUnless { desk.kid }
                        FactCard(t.label, Modifier.weight(1f).fillMaxHeight().press { if (opens != null) desk.openFact(opens, kind) else all() }) { Value(t.value) }
                    }
                    if (row.size < side) Spacer(Modifier.weight(1f))
                }
            }
            if (source != null) FactCard(tr("Based on"), Modifier.fillMaxWidth()) {
                Value(source.title)
                val note = TitleLine.joined(source.authors.joinToString(" & "), source.year?.toString())
                if (note.isNotEmpty()) Text(note, color = Theme.inkMuted, style = Type.footnote)
            }
            Row(Modifier.fillMaxWidth().press(go = all).heightIn(min = 48.dp), Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
                Text(tr("All details"), style = Type.subheadline.semibold)
                Symbol("chevron.forward", size = 16.dp)
            }
        }
    }
}

@Composable
private fun FactCard(label: String, modifier: Modifier, words: @Composable ColumnScope.() -> Unit) {
    Column(modifier.clip(Theme.cardShape).background(raised).padding(horizontal = 14.dp, vertical = 12.dp), Arrangement.spacedBy(2.dp, Alignment.CenterVertically)) {
        Text(label, color = Theme.inkMuted, style = Type.footnote)
        words()
    }
}

@Composable
private fun Value(words: String) = Text(words, style = Type.subheadline.semibold, maxLines = 2, overflow = TextOverflow.Ellipsis)

/** Every credit and every fact, for who wants them all. */
@Composable
internal fun DetailsSheet(credits: List<TitleFacts.Credit>, lines: List<TitleFacts.Line>, names: List<Pair<String, String>>, kind: String, onClose: () -> Unit) {
    val desk = LocalTitles.current
    val way = LocalWay.current
    // The sheet goes first: a page opened beneath it would not be seen.
    fun leave(open: () -> Unit): (() -> Unit)? = if (desk.kid) null else ({ onClose(); open() })
    SheetHead(tr("Details"), onClose)
    LazyColumn(
        Modifier.fillMaxWidth(), contentPadding = PaddingValues(start = Theme.inset, end = Theme.inset, top = 12.dp, bottom = LocalBarRoom.current),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        items(credits.size, { "credit ${credits[it].label}" }) { i ->
            val c = credits[i]
            Fact(Words.current.text(c.label)) {
                Names(c.people, { it.name }) { p -> if (p.number > 0) leave { way.open(Page.Person(PersonRef(p.number.toLong(), p.name, p.photo)), null) } else null }
            }
        }
        items(lines.size, { "fact ${lines[it].label}" }) { i ->
            val l = lines[i]
            val links = (l.value as? TitleFacts.Value.Links)?.links
            if (links != null) Fact(Words.current.text(l.label)) { Names(links, ::shown) { link -> leave { desk.openFact(link, kind) } } }
            else said(l)?.let { words -> Fact(Words.current.text(l.label)) { Word(words, null) } }
        }
        items(names.size, { "name ${names[it].first}" }) { i -> Fact(Words.current.text(names[i].first)) { Word(names[i].second, null) } }
    }
}

@Composable
private fun <T> Names(all: List<T>, name: (T) -> String, open: (T) -> (() -> Unit)?) =
    all.forEachIndexed { i, t -> Word(name(t) + if (i < all.lastIndex) ", " else "", open(t)) }

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Fact(label: String, words: @Composable () -> Unit) {
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(2.dp)) {
        Text(label, color = Theme.inkMuted, style = Type.footnote)
        FlowRow(itemVerticalAlignment = Alignment.CenterVertically) { words() }
    }
}

/** Pressed over 48 dp, a link takes no more room among the lines than its words. */
@Composable
private fun Word(words: String, open: (() -> Unit)?) {
    if (open == null) return Text(words, style = Type.body)
    val high = remember { intArrayOf(0) }
    Text(
        words,
        Modifier.layout { part, room ->
            val p = part.measure(room)
            layout(p.width, high[0]) { p.place(0, (high[0] - p.height) / 2) }
        }.press(to = 0.98f, go = open).sizeIn(minWidth = 48.dp, minHeight = 48.dp).wrapContentHeight().layout { part, room ->
            val p = part.measure(room)
            high[0] = p.height
            layout(p.width, p.height) { p.place(0, 0) }
        },
        style = Type.body,
    )
}

/** What TMDB says of how far a title is; any other word stays as it came. */
private val statuses = setOf(
    trKey("Returning Series"), trKey("Released"), trKey("Planned"), trKey("In Production"), trKey("Post Production"), trKey("Pilot"), trKey("Rumored"),
    trKey("Ended"), trKey("Canceled"),
)

private val language get() = Locale.forLanguageTag(Words.current.language)

private fun said(l: TitleFacts.Line): String? = when (val v = l.value) {
    is TitleFacts.Value.Text ->
        if (l.label == "Status" && v.text in statuses) Words.current.text(v.text)
        else EpisodeText.date(v.text.takeIf { it.length == 10 && it.getOrNull(4) == '-' }?.let { "${it}T00:00:00.000Z" }) ?: v.text
    is TitleFacts.Value.Seasons -> "${v.number} · ${tr("{n} episodes", "n" to v.episodes)}"
    is TitleFacts.Value.Votes -> "${v.score} · ${tr("{n} votes", "n" to NumberFormat.getIntegerInstance(language).format(v.count))}"
    is TitleFacts.Value.Source -> TitleLine.joined(v.adaptation.title, v.adaptation.authors.joinToString(" & "), v.adaptation.year?.toString())
    is TitleFacts.Value.Made -> v.words.joinToString(" · ")
    // Podcasts are for reading beside a film: the Mac's.
    is TitleFacts.Value.Talks -> null
    is TitleFacts.Value.Links -> null
}

/** A linked name, in the language of the app where it has one there. */
private fun shown(link: FactLink): String = when (link.kind) {
    FactLink.Kind.genre -> Words.current.text(link.name)
    FactLink.Kind.country -> runCatching { Locale.Builder().setRegion(link.id).build().getDisplayCountry(language) }.getOrNull().known(link)
    FactLink.Kind.language -> Locale.forLanguageTag(link.id).getDisplayLanguage(language).known(link).replaceFirstChar { it.titlecase(language) }
    else -> link.name
}

/** Java answers with the code itself, or that it knows none. */
private fun String?.known(link: FactLink) = this?.takeUnless { it.isBlank() || it.equals(link.id, ignoreCase = true) || it.startsWith("Unknown") } ?: link.name
