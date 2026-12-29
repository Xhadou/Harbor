package app.harbor.phone.pages.title

import app.harbor.core.library.Reminder
import app.harbor.core.library.ReminderDesk
import app.harbor.phone.base.SourcesRequest
import app.harbor.tv.Meta

/*
 * What a title's page has from the app's other pages. Each has a part that does nothing, for an app
 * without them; whoever makes the real one puts it into the profile's `AppTitleDesk`.
 */

/** Shows the profile is told of new episodes of. */
open class TitleReminders {
    open val offered: Boolean get() = false
    /** The id it is reminded of the show by; null where it isn't. */
    open fun known(ids: List<String>): String? = null
    open fun set(title: Meta) {}
    open fun remove(id: String) {}
}

class KeptReminders(private val desk: ReminderDesk) : TitleReminders() {
    override val offered: Boolean get() = true
    override fun known(ids: List<String>): String? = ids.firstOrNull { it in desk.state.value.all }
    override fun set(title: Meta) { desk.set(Reminder(title.id, title.name, title.poster)) }
    override fun remove(id: String) { desk.remove(id) }
}

/** The sources a profile played from before. */
interface PlayedSources {
    /** This very film or episode was played from one that is remembered. */
    fun played(request: SourcesRequest): Boolean
    /** The episode's season keeps to one. */
    fun season(request: SourcesRequest): Boolean
}

/** The profile's collections, for a film series kept as one. */
interface SagaKeeper {
    fun has(name: String): Boolean
    fun keep(name: String, films: List<Meta>)
}
