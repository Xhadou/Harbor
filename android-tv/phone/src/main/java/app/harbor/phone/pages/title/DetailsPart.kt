package app.harbor.phone.pages.title

import androidx.compose.foundation.background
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.titles.Adaptation
import app.harbor.core.titles.CommentsModel
import app.harbor.core.data.Award
import app.harbor.core.titles.TitleAward
import app.harbor.core.titles.TitleBackground
import app.harbor.core.titles.TitleFacts
import app.harbor.core.titles.TitleState
import app.harbor.phone.look.Art
import app.harbor.phone.look.AwardMark
import app.harbor.phone.look.HarborSheet
import app.harbor.phone.look.Shelf
import app.harbor.phone.look.ShelfHead
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.arrives
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold

/** Who made it, the facts, where it streams, what it won and what is said of it. */
@Composable
internal fun DetailsPart(state: TitleState) {
    val desk = LocalTitles.current
    val scope = rememberCoroutineScope()
    val facts by produceState<TitleFacts?>(null, state.meta.id, state.loaded) { value = desk.facts(state.meta) }
    val awards by produceState(emptyList<Pair<TitleAward, Award?>>(), state.meta.id, state.loaded) { value = desk.awards(state.meta).map { it to desk.prize(it) } }
    val comments = remember(state.meta.id, state.loaded) { if (desk.kid) null else desk.comments(scope, state.meta, null) }
    val anime = rememberAnime(state)
    val places = rememberPlaces(state)
    val animeAwards = rememberAnimeAwards(state, anime)
    val elsewhere by produceState(emptyList<ElsewhereTalk>(), state.meta.id, state.loaded) { if (state.loaded && !desk.kid) value = desk.talkElsewhere(scope, state.meta) }
    var other by remember { mutableStateOf<ElsewhereTalk?>(null) }
    var talking by remember { mutableStateOf<CommentsModel?>(null) }
    var whole by remember { mutableStateOf(false) }
    val source by produceState<Adaptation?>(null, state.meta.id, facts != null) { value = if (facts == null) null else desk.adaptation(state.meta) }
    val crew = remember(facts) { CrewMember.all(facts?.credits.orEmpty()) }
    val lines = remember(facts, source) { facts?.lines(TitleBackground(source)).orEmpty() }
    val tiles = remember(lines) { FactTile.all(lines, state.isMovie) }
    val names = anime?.names(state.meta.name).orEmpty()
    val kind = facts?.kind ?: "movie"

    Column(verticalArrangement = Arrangement.spacedBy(Theme.rows)) {
        // An anime's are Kitsu's, which knows the services for it.
        val services = (anime?.services?.ifEmpty { null } ?: facts?.services).orEmpty().filter { it.link != null }
        if (services.isNotEmpty() && !desk.kid) Box(Modifier.arrives()) { WatchOn(services) }
        if (awards.isNotEmpty() || animeAwards.isNotEmpty() || places.isNotEmpty()) Column(Modifier.arrives(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            ShelfHead(tr("Awards & Recognition"))
            AnimeAwardRows(animeAwards)
            awards.forEach { (a, prize) ->
                MoreRow(a.shorthand, TitleLine.joined(count(a.wins, "Win", "Wins"), count(a.nominations, "Nomination", "Nominations"), a.years), Modifier.padding(horizontal = Theme.inset), mark = prize) { desk.openAward(a) }
            }
            PlaceRows(places)
        }
        if (comments != null || elsewhere.isNotEmpty()) Column(Modifier.arrives(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            ShelfHead(tr("Comments"))
            if (comments != null) MoreRow(tr("Trakt Comments"), null, Modifier.padding(horizontal = Theme.inset)) { talking = comments }
            elsewhere.forEach { t ->
                MoreRow(if (t is ElsewhereTalk.Threads) tr("AniList Comments") else tr("Letterboxd Reviews"), null, Modifier.padding(horizontal = Theme.inset)) { other = t }
            }
        }
        val f = facts
        if (crew.isNotEmpty()) Box(Modifier.arrives()) { CrewPart(crew, "crew ${state.meta.id}") }
        if (f?.credits.orEmpty().isNotEmpty() || lines.isNotEmpty() || names.isNotEmpty()) Box(Modifier.arrives()) { FactsPart(tiles, source, kind) { whole = true } }
        if (!desk.kid && !desk.hasKey && f == null && state.loaded && state.extras?.cast.orEmpty().all { it.id == null }) {
            Text(tr("With a TMDB key, this page also has photos of the cast, their other work, and titles like this one."), Modifier.padding(horizontal = Theme.inset), Theme.inkSubtle, style = Type.footnote)
        }
    }
    CommentsSheet(talking) { talking = null }
    HarborSheet(whole, { whole = false }) { DetailsSheet(facts?.credits.orEmpty(), lines, names, kind) { whole = false } }
    ElsewhereTalkSheet(other, desk.flag("blurComments"), desk.flag("anilistBlurComments")) { other = null }
}

private fun count(n: Int, one: String, many: String) = if (n == 0) null else "$n ${Words.current.text(if (n == 1) one else many)}"

/** [mark]: the award whose mark stands before the line. */
@Composable
internal fun MoreRow(words: String, note: String?, modifier: Modifier = Modifier, mark: Award? = null, go: () -> Unit) {
    Row(modifier.fillMaxWidth().press(to = 0.99f, go = go).heightIn(min = 48.dp).padding(vertical = 9.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        if (mark != null) AwardMark(mark, 44.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Text(words, style = Type.body)
            if (!note.isNullOrEmpty()) Text(note, color = Theme.inkMuted, style = Type.footnote)
        }
        Symbol("chevron.forward", size = 16.dp, tint = Theme.inkSubtle)
    }
}

@Composable
private fun WatchOn(services: List<TitleFacts.Service>) {
    val web = LocalUriHandler.current
    Shelf(tr("Watch on"), services, { it.id }) { _, s ->
        Row(
            Modifier.press { s.link?.let { runCatching { web.openUri(it) } } }.clip(Theme.cardShape).background(Theme.surface).heightIn(min = 48.dp)
                .padding(start = if (s.logo == null) 16.dp else 8.dp, end = 16.dp),
            Arrangement.spacedBy(10.dp), Alignment.CenterVertically,
        ) {
            s.logo?.let { Art(it, 32.dp, Modifier.size(32.dp).clip(RoundedCornerShape(8.dp))) }
            Text(s.name, style = Type.subheadline.semibold, maxLines = 1)
        }
    }
}
