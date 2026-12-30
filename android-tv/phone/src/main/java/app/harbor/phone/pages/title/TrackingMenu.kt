package app.harbor.phone.pages.title

import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.base.tr
import app.harbor.core.tracking.DropOutcome
import app.harbor.core.tracking.PmdbFailure
import app.harbor.core.tracking.PmdbStanding
import app.harbor.core.tracking.PublicMetaLists
import app.harbor.core.tracking.TitleStanding
import app.harbor.core.titles.TrackedIds
import app.harbor.core.titles.animeIds
import app.harbor.core.titles.trackedIds
import app.harbor.core.tracking.TrackedStatus
import app.harbor.core.tracking.TrackerLists
import app.harbor.core.tracking.drop
import app.harbor.core.tracking.put
import app.harbor.core.tracking.standing
import app.harbor.core.tracking.takeOff
import app.harbor.core.tracking.watchedOnTrakt
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Question
import app.harbor.phone.look.Says
import app.harbor.tv.Meta
import app.harbor.tv.Tracker
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/**
 * The trackers' part of a title's More menu (TitleMore.swift). [look] as the title opens, then
 * [items] each time the menu does.
 *
 * [forget] takes the dropped show out of Continue Watching and answers false where that couldn't
 * be saved; nothing is then told to the trackers.
 */
@Stable
class TrackingModel(
    private val lists: TrackerLists,
    private val publicMeta: PublicMetaLists?,
    private val profile: String,
    private val meta: Meta,
    private val scope: CoroutineScope,
    private val forget: suspend (TitleStanding) -> Boolean,
) {
    var standing by mutableStateOf<TitleStanding?>(null)
        private set
    var pmdb by mutableStateOf<PmdbStanding?>(null)
        private set

    fun look() {
        scope.launch { pmdb = quietly { publicMeta?.standing(profile, meta) } }
        scope.launch { quietly { standing = lists.standing(trackedIds(meta, animeIds(meta, isAnime = false))) } }
    }

    fun items(): List<MenuItem> = buildList {
        pmdb?.let { p ->
            val list = p.list ?: tr("Watchlist")
            add(MenuItem.Deed(if (p.on) tr("Remove from {list} on PMDB", "list" to list) else tr("Add to {list} on PMDB", "list" to list), if (p.on) "minus.circle" else "plus") { togglePublicMeta(p) })
        }
        val s = standing ?: return@buildList
        for ((t, add) in listOf(Tracker.Mal to tr("Add to MAL"), Tracker.Simkl to tr("Add to Simkl"), Tracker.AniList to tr("Add to AniList"))) {
            val x = s.on[t] ?: continue
            val now = x.status
            if (now == null) add(MenuItem.Deed(add, "plus") { move(s, t, TrackedStatus.Planned) })
            else add(MenuItem.Sub("${t.label} · ${tr(now.label)}", "checkmark", TitleStanding.choices(t, s.ids.isMovie).map { status ->
                MenuItem.Deed(tr(status.label), on = status == now) { if (status != now) move(s, t, status) }
            } + MenuItem.Deed(tr("Remove from list"), "trash", danger = true) { move(s, t, null) }))
        }
        if (s.marksOnTrakt) add(MenuItem.Deed(tr("Mark watched on Trakt"), "eye") { markOnTrakt(s.ids) })
        if (s.canDrop) add(MenuItem.Deed(tr("Drop show"), "nosign", danger = true) { askToDrop(s) })
    }

    private fun failed() = Says.say(tr("Couldn't save the change. Try again."), "exclamationmark.triangle")

    private fun togglePublicMeta(p: PmdbStanding) {
        scope.launch {
            try {
                pmdb = publicMeta?.toggle(profile, p)
            } catch (e: CancellationException) {
                throw e
            } catch (e: PmdbFailure) {
                Says.say(tr(e.words), "exclamationmark.triangle")
            } catch (e: Exception) {
                failed()
            }
        }
    }

    private fun move(s: TitleStanding, t: Tracker, status: TrackedStatus?) {
        scope.launch {
            val was = s.on[t] ?: return@launch
            val became = quietly {
                if (status != null) lists.put(s, t, status)
                else { lists.takeOff(s, t); was.copy(status = null, progress = 0, entry = 0) }
            } ?: return@launch failed()
            standing = standing?.let { it.copy(on = it.on + (t to became)) }
        }
    }

    private fun markOnTrakt(ids: TrackedIds) {
        scope.launch {
            if (quietly { lists.watchedOnTrakt(ids) } != null) Says.say(tr("Marked as watched"), "eye") else failed()
        }
    }

    private fun askToDrop(s: TitleStanding) = Says.ask(
        Question(
            tr("Drop show?"),
            tr("\"{title}\" will be removed from Continue Watching and marked Dropped on connected trackers that support it.", "title" to meta.name),
            tr("Drop show"), danger = true,
        ) {
            if (quietly { forget(s) } != true) {
                Says.ask(Question(tr("Drop show"), tr("Couldn't save. Check your internet connection and try again.")))
                return@Question
            }
            val outcomes = lists.drop(s)
            val wrong = outcomes.filter { it.result != DropOutcome.Result.Dropped }
            if (wrong.isEmpty()) Says.say(tr("Dropped {title}", "title" to meta.name), "nosign") else {
                val did = outcomes.filter { it.result == DropOutcome.Result.Dropped }.map { it.tracker.label }
                val lines = listOfNotNull(did.takeIf { it.isNotEmpty() }?.let { tr("Dropped on: {services}", "services" to it.joinToString(", ")) }) + wrong.map {
                    if (it.result == DropOutcome.Result.Failed) tr("{service} didn't confirm the change.", "service" to it.tracker.label)
                    else tr("{service} doesn't have this title.", "service" to it.tracker.label)
                }
                Says.ask(Question(tr("Drop show"), lines.joinToString("\n")))
            }
            look()
        },
    )
}
