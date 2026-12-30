package app.harbor.core.titles

import app.harbor.core.library.LocalStore
import app.harbor.tv.Video
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive

/** What the profile chose for a show's list, asked for as it is needed; as it stands here, nothing. */
open class EpisodeChoices {
    /** TheTVDB, where it may be asked about this show: with a key of the profile's own, or for an anime. */
    open val tvdb: Tvdb? get() = null
    /** The profile's language, as TMDB writes it. */
    open val language: String get() = "en"
    /** The order the episodes stand in; null for the one the addon has them in. */
    open val order: TvdbOrder.Kind? get() = null
    /** The show's orders can be picked from. */
    open val offersOrders: Boolean get() = false
    open val offersArcs: Boolean get() = false
    /** Episodes can be hidden; without it the hidden ones are simply there again. */
    open val hides: Boolean get() = false
    open fun choose(order: TvdbOrder.Kind?) {}
    /** "2:4" of each that was hidden. */
    open fun hidden(show: String): Set<String> = emptySet()
    open fun hide(show: String, v: Video, on: Boolean) {}
}

/** The episodes a profile hid, kept as the released app keeps them (hidden-episodes.ts). */
class HiddenEpisodes(private val store: LocalStore, profile: String) {
    private val key = "harbor.hiddenepisodes.v1.$profile"
    private val all: List<String>
        get() = store.string(key)?.let { runCatching { Json.parseToJsonElement(it) as? JsonArray }.getOrNull() }.orEmpty().mapNotNull { it.content }

    fun of(show: String): Set<String> = all.mapNotNull { k ->
        val p = k.split('|')
        if (p.size == 3 && p[0] == show) "${p[1]}:${p[2]}" else null
    }.toSet()

    fun set(show: String, v: Video, hidden: Boolean) {
        val k = "$show|${v.season}|${v.episode}"
        val now = all.filter { it != k } + if (hidden) listOf(k) else emptyList()
        store.set(JsonArray(now.map(::JsonPrimitive)).toString(), key)
    }
}

/** What the menu beside a show's heading lists: its seasons, a story's parts, or the seasons of another order. */
data class EpisodeGroup(
    val key: Key,
    val name: String,
    /** "Season 2", where the name is another. */
    val pill: String?,
    /** How many episodes, and from when. */
    val note: String,
    /** "New", "Ongoing" or "Upcoming". */
    val tag: String? = null,
) {
    sealed interface Key {
        data class Season(val number: Int) : Key
        data class Arc(val id: String) : Key
        data class Ordered(val number: Int) : Key
    }
}
