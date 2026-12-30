package app.harbor.core.library

import app.harbor.tv.Meta
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

data class Reminders(val all: Map<String, Reminder> = emptyMap(), /** Shows with news since the Calendar was last open. */ val unseen: List<String> = emptyList()) {
    val list: List<Reminder> get() = all.values.sortedByDescending { it.createdAt }
}

/**
 * The active profile's reminders: looks at its shows when asked (a few times a day) and says
 * what has come out. `meta` gives a show's episodes; `tell` posts the notice.
 */
class ReminderDesk(
    scope: CoroutineScope,
    private val store: ReminderStore,
    private val meta: suspend (Reminder) -> Meta?,
    private val tell: (Reminder, Reminder.News) -> Unit,
    /** There is something else to plan. */
    private val changed: () -> Unit = {},
) : PageModel<Reminders>(scope, Reminders()) {
    private var profile: String? = null

    fun turn(to: String?) {
        if (to == profile) return
        profile = to
        set { Reminders(to?.let(store::all).orEmpty(), to?.let(store::unseen).orEmpty()) }
        changed()
    }

    private fun keep() {
        profile?.let { store.keep(now.all, it) }
        changed()
    }

    private fun mark(ids: List<String>) {
        set { copy(unseen = ids) }
        profile?.let { store.keepUnseen(ids, it) }
    }

    fun set(r: Reminder) {
        set { copy(all = all + (r.id to r)) }
        keep()
        // What is out already isn't news: note it now.
        if (r.seenKeys == null) scope.launch { look(r.id) }
    }

    fun remove(id: String) {
        if (id !in now.all) return
        set { copy(all = all - id) }
        keep()
        if (id in now.unseen) mark(now.unseen - id)
    }

    fun clearUnseen() {
        if (now.unseen.isNotEmpty()) mark(emptyList())
    }

    suspend fun look(only: String? = null) {
        val mine = profile ?: return
        for (id in now.all.keys.sorted()) {
            if (only != null && id != only) continue
            val videos = now.all[id]?.let { attempt { meta(it) } }?.videos ?: continue
            // Changed or taken off while the addon answered.
            if (profile != mine) return
            val (next, news) = now.all[id]?.look(videos) ?: continue
            if (next != now.all[id]) {
                set { copy(all = all + (id to next)) }
                store.keep(now.all, mine)
            }
            if (news != null) {
                tell(next, news)
                if (id !in now.unseen) mark(now.unseen + id)
            }
        }
    }
}
