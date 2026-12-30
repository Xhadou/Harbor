package app.harbor.tv

import android.content.SharedPreferences
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/**
 * Settings changed while it wasn't known which profiles share them: the roster an older version saved
 * doesn't say. The change went to its own profile alone, and goes to the others once the account has
 * said that they share. Only the fields are kept: what counts is what the profile has in them by then.
 */
internal class ChangesToShare(private val prefs: SharedPreferences) {
    private val all: Map<String, Set<String>>
        get() = prefs.getString(KEY, null)?.let { runCatching { Parser.parseToJsonElement(it) as? JsonObject }.getOrNull() }.orEmpty()
            .mapValues { (_, v) -> v.arr().orEmpty().mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.toSet() }

    private fun keep(next: Map<String, Set<String>>) {
        val e = prefs.edit()
        if (next.isEmpty()) e.remove(KEY) else e.putString(KEY, JsonObject(next.mapValues { (_, v) -> JsonArray(v.map(::JsonPrimitive)) }).toString())
        e.apply()
    }

    /** `fields` were saved for `id` alone, where `among` holds one of which it isn't known. */
    @Synchronized fun add(id: String, fields: Set<String>, among: List<TvProfile>) {
        val synced = fields.filterTo(HashSet()) { SettingScope.of(it) == SettingScope.Synced }
        if (synced.isEmpty() || among.none { !it.settingsKnown }) return
        keep(all + (id to all[id].orEmpty() + synced))
    }

    @Synchronized private fun drop(id: String) = keep(all - id)

    /** Nothing while it still isn't known; what couldn't be saved for one of them stays for the next time. */
    suspend fun spread(store: ProfileSettingsStore, tv: TvSettings, among: List<TvProfile>) {
        if (among.isEmpty() || among.any { !it.settingsKnown }) return
        for ((id, fields) in all) {
            val others = settingsSharers(among, id) - id
            if (others.isEmpty()) { drop(id); continue }
            val doc = store.read(id) ?: continue
            val changes = fields.associateWith { doc[it] }
            others.forEach { to -> fields.forEach { tv.followProfile(to, it) } }
            store.chosen(others, changes)
            if (others.map { store.writeChosen(it, changes) }.all { it }) drop(id)
        }
    }

    private companion object { const val KEY = "settingsToShare" }
}
