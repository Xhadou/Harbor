package app.harbor.phone.pages.title

import app.harbor.core.base.tr
import app.harbor.core.titles.EpisodesModel
import app.harbor.core.titles.TitleModel
import app.harbor.core.titles.TitleState
import app.harbor.core.titles.releasedEpisodes
import app.harbor.phone.base.CardDesk
import app.harbor.phone.base.ReminderMenu
import app.harbor.phone.base.Way
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Says
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

internal fun unsaved() = Says.say(tr("Couldn't save the change. Try again."), "exclamationmark.triangle")

/** The bar's More: marks, a random episode, collections, then the reminder and the trackers. */
internal fun moreItems(
    state: TitleState, model: TitleModel, episodes: EpisodesModel?, desk: TitleDesk, cards: CardDesk, way: Way, scope: CoroutineScope, remind: ReminderMenu?,
): List<MenuItem> = buildList {
    val m = state.meta
    if (state.isMovie) {
        val seen = state.filmWatched
        add(MenuItem.Deed(if (seen) tr("Mark as unwatched") else tr("Mark as watched"), if (seen) "eye.slash" else "eye") {
            scope.launch { if (desk.markFilm(m, !seen)) model.filmMarked(!seen) else unsaved() }
        })
    } else {
        val out = releasedEpisodes(m.videos, System.currentTimeMillis())
        if (out.isNotEmpty()) {
            val seen = out.all { "${it.season}:${it.episode}" in state.watched }
            if (episodes != null) add(MenuItem.Deed(if (seen) tr("Mark released episodes as unwatched") else tr("Mark released episodes as watched"), if (seen) "eye.slash" else "eye") {
                episodes.markAllReleased(!seen)
            })
            add(MenuItem.Deed(tr("Play a random episode"), "shuffle") {
                val pick = out.random()
                way.play(state, desk, m.videos.firstOrNull { it.season == pick.season && it.episode == pick.episode })
            })
        }
    }
    add(MenuItem.Sub(tr("Add to collection"), "rectangle.stack", buildList {
        add(MenuItem.Deed(tr("New collection"), "plus") { cards.newCollection(m) })
        cards.collections(m).forEach { c -> add(MenuItem.Deed(c.name, on = c.has) { cards.put(m, c.id, !c.has) }) }
    }))
    // A film has nothing more to come.
    if (!state.isMovie && remind != null) add(remind.item(m))
    addAll(desk.more(state))
}
