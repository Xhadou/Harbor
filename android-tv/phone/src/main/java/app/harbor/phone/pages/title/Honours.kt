package app.harbor.phone.pages.title

import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.browse.Awards
import app.harbor.core.browse.CanonPlace
import app.harbor.core.browse.TitleAward
import app.harbor.core.browse.places
import app.harbor.core.titles.AnimeDetails
import app.harbor.core.titles.TitleState
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.look.Theme
import app.harbor.phone.pages.discover.LocalBrowseDesk

/** Where the kept lists have the title; nothing for a child. */
@Composable
internal fun rememberPlaces(state: TitleState): List<CanonPlace> {
    val kid = LocalTitles.current.kid
    val lists = LocalBrowseDesk.current.lists
    val m = state.meta
    val imdb = (m.imdb_id ?: m.id).takeIf { it.startsWith("tt") }?.substringBefore(':')
    val places by produceState(emptyList<CanonPlace>(), lists, imdb, kid) {
        value = if (kid || imdb == null) emptyList() else lists?.places(imdb, !state.isMovie).orEmpty()
    }
    return places
}

/** An anime's own prizes, by any of the names it goes by. */
@Composable
internal fun rememberAnimeAwards(state: TitleState, anime: AnimeDetails?): List<TitleAward> {
    val lists = LocalBrowseDesk.current.lists
    val history = remember(lists) { lists?.let(::Awards) }
    val m = state.meta
    val won by produceState(emptyList<TitleAward>(), history, anime) {
        value = if (anime == null) emptyList() else history?.ofAnime(
            listOfNotNull(m.name, anime.english, anime.romaji) + anime.synonyms, m.releaseInfo?.take(4)?.toIntOrNull(),
        ).orEmpty()
    }
    return won
}

@Composable
internal fun AnimeAwardRows(awards: List<TitleAward>) {
    val way = LocalWay.current
    awards.forEach { a ->
        val note = TitleLine.joined(counted(a.wins, "Win", "Wins"), counted(a.nominations, "Nomination", "Nominations"), a.years)
        MoreRow(Words.current.text(a.prize.title), note, Modifier.padding(horizontal = Theme.inset), mark = a.prize) { way.open(Page.Prize(a.prize), null) }
    }
}

@Composable
internal fun PlaceRows(places: List<CanonPlace>) {
    val way = LocalWay.current
    places.forEach { p ->
        val note = TitleLine.joined(Words.current.text(p.list.curator), p.place?.let { "#$it" })
        MoreRow(Words.current.text(p.list.title), note, Modifier.padding(horizontal = Theme.inset)) { way.open(Page.Curated(p.list.id), null) }
    }
}

private fun counted(n: Int, one: String, many: String) = if (n == 0) null else "$n ${Words.current.text(if (n == 1) one else many)}"
