package app.harbor.tv

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

enum class SettingsTopic(val label: String, val note: String) {
    Account("Account & profiles", "Profiles, your Harbor account, and importing from Stremio"),
    Playback("Playback", "What plays next, skipping, and how the picture and sound start"),
    Languages("Languages & subtitles", "The languages Harbor looks for, and how subtitles look"),
    Addons("Addons & sources", "Where titles and sources come from, and which sources come first"),
    Connections("Connections & keys", "Services that keep track of what you watch, and the keys Harbor uses"),
    ThisTv("This TV", "How Harbor looks and moves on this TV, and its updates"),
}

/** A page opened under a topic. [key] is what the topic's page understands, and may carry an id ("profile:<syncId>"). */
data class SettingsStep(val key: String, val title: String)

/** Where Settings is. Kept by the model, so leaving Settings and coming back finds it where it was. */
class SettingsNav {
    var topic by mutableStateOf(SettingsTopic.Account)
        private set
    private val steps = mutableStateListOf<SettingsStep>()
    // The row each page was opened from, so going up lands on it again.
    private val openers = mutableListOf<String?>()
    private var lastReturn: String? = null

    /** The pages opened under the topic, outermost first. */
    val path: List<SettingsStep> get() = steps

    /** The focus is on the right side, in the topic's page or one under it, rather than in the topics. */
    var inPage by mutableStateOf(false)
        private set

    /** The topic the focus is on in the column; a different one closes what was open under the last. */
    fun choose(t: SettingsTopic) {
        if (t == topic) return
        topic = t
        steps.clear(); openers.clear()
        inPage = false; lastReturn = null
    }

    /** Moves from the topics into the topic's page. */
    fun enter() { inPage = true; lastReturn = null }

    /** Opens a page from the row [from]; the focus starts on its row [on], or its first. */
    fun open(step: SettingsStep, from: String? = null, on: String? = null) {
        steps.add(step); openers.add(from)
        inPage = true; lastReturn = on
    }

    /** Straight to a page from elsewhere in the app; [path] is what lies between, each opened from the row of its title. */
    fun goTo(t: SettingsTopic, vararg path: SettingsStep) {
        topic = t
        steps.clear(); openers.clear()
        path.forEach { open(it, from = it.title) }
    }

    /** Up one layer: a page to the one under it, the topic's page to the topics. False at the topics. */
    fun up(): Boolean {
        if (steps.isNotEmpty()) {
            steps.removeAt(steps.lastIndex)
            lastReturn = openers.removeAt(openers.lastIndex)
            return true
        }
        if (inPage) { inPage = false; lastReturn = null; return true }
        return false
    }

    /** The row to put the focus on: the one that opened the page just left by [up], or where a page just opened starts. */
    fun returnKey(): String? = lastReturn

    /** A page's title as the path shows it, once what it is named after (a profile) is renamed. */
    fun retitle(key: String, title: String) {
        val i = steps.indexOfFirst { it.key == key }
        if (i >= 0 && steps[i].title != title) steps[i] = steps[i].copy(title = title)
    }

    /** A key unique to the page on screen, for its rows' focus. */
    fun pageId(): String = (listOf(topic.name) + steps.map { it.key }).joinToString("/")
}
