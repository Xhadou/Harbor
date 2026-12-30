package app.harbor.phone.pages.library

import app.harbor.core.base.tr
import app.harbor.core.library.LibraryEntry
import app.harbor.core.library.ownAnimeId
import app.harbor.phone.look.Question
import app.harbor.phone.look.Says

/** Where a line of the history is kept, and so where it can be taken from. */
enum class HistoryPlace {
    stremio,
    /** The profile's own record in the Harbor account. */
    harbor;

    companion object {
        /** `own`: the profile's history without its trackers'. Null for what no one but its tracker can take away. */
        fun of(e: LibraryEntry, own: List<LibraryEntry>, stremio: Boolean): HistoryPlace? = when {
            own.none { it.id == e.id } -> null
            !stremio -> harbor
            ownAnimeId(e.id) -> null
            else -> HistoryPlace.stremio
        }
    }
}

/** There is no way back from it, so it is asked about, and said where it didn't happen. `here`: its profile is still on. */
internal fun askToForget(e: LibraryEntry, place: HistoryPlace, here: () -> Boolean, forget: suspend () -> Boolean, done: suspend () -> Unit) = Says.ask(
    Question(tr("Remove from history?"), tr("Where you were in \"{name}\" is forgotten too.", "name" to e.item.name), tr("Remove"), danger = true) {
        val gone = here() && forget()
        if (here()) {
            if (gone) done()
            else Says.say(
                if (place == HistoryPlace.harbor) tr("Nothing was changed: this device can't write to your account right now. Sign in to Harbor again, then try once more.")
                else tr("Couldn't save. Check your internet connection and try again."),
                "exclamationmark.triangle",
            )
        }
    },
)
