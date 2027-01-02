package app.harbor.phone.pages.settings

import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import app.harbor.core.library.LocalStore
import app.harbor.phone.base.PrefsStore
import app.harbor.phone.look.*
import app.harbor.tv.AppModel
import app.harbor.tv.PhoneSettings

/** The settings this profile changed on this device, newest first. Never synced. */
class RecentChanges(private val store: LocalStore, profile: String) {
    private val key = "settings.changed.$profile"
    val ids: List<String> get() = store.string(key)?.split("\n").orEmpty().filter { it.isNotEmpty() }

    fun record(rows: Collection<String>) {
        if (rows.isEmpty()) return
        store.set((rows.toList() + ids.filter { it !in rows }).take(MOST).joinToString("\n"), key)
    }

    companion object {
        private const val MOST = 5
        const val STORE = "settings-changes"
    }
}

internal fun recentStore(context: android.content.Context): LocalStore = PrefsStore(context.applicationContext, RecentChanges.STORE)

/**
 * Keeps what is changed by hand, of whoever is on then and only what Settings has a row for. Joined when the app
 * starts: the player changes settings too, with Settings never opened.
 */
internal fun keepChanges(settings: PhoneSettings, store: LocalStore, who: () -> String?, catalog: () -> SettingsCatalog) {
    settings.changed = { keys ->
        who()?.let { id ->
            val found = catalog().hits().mapTo(HashSet()) { it.row.id }
            RecentChanges(store, id).record(keys.filter { it in found })
        }
    }
}

/** The words offered before a search of Settings is typed: only those that find something. */
object SettingsChips {
    val words = listOf(trKey("Subtitles"), trKey("Quality"), trKey("PIN"), trKey("Trakt"), trKey("Addons"), trKey("Language"), trKey("Downloads"), trKey("Trailers"), trKey("Notifications"), trKey("Kids"))

    fun offered(words: List<String>, finds: (String) -> Boolean): List<String> = words.filter(finds)
}

/** What a setting stands at, where that is short enough to say. `key`: its settings field, or a row's own name. */
fun SettingsCatalog.stands(key: String): String? {
    // One of a few is drawn as a row for each; search finds them under one name.
    checksOf(key).takeIf { it.isNotEmpty() }?.let { all -> return all.firstOrNull { (it.control as Control.Check).on() }?.let { tr(it.label) } }
    val row = row(key) ?: return null
    return when (val c = row.control) {
        is Control.Toggle -> tr(if (c.get()) "On" else "Off")
        is Control.Menu -> c.options().firstOrNull { it.value == c.get() }?.let { if (it.plain) it.label else tr(it.label) }
        is Control.Pick -> c.options().firstOrNull { it.value == c.get() }?.label
        else -> row.says?.invoke()
    }
}

/** Before anything is typed into the search of Settings. */
@Composable
internal fun ColumnScope.BeforeSearch(catalog: SettingsCatalog, app: AppModel, refused: Set<String>, pick: (String) -> Unit, go: (SettingsCatalog.Hit) -> Unit) {
    val me = app.active ?: return
    val context = LocalContext.current
    val hits = catalog.hits(refused)
    val words = remember(hits.size) { SettingsChips.offered(SettingsChips.words.map { tr(it) }) { catalog.search(hits, it).isNotEmpty() } }
    if (words.isNotEmpty()) Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp), Arrangement.spacedBy(4.dp)) {
        Text(tr("Try"), Modifier.semantics { heading() }, style = Type.title3.bold)
        @OptIn(ExperimentalLayoutApi::class)
        FlowRow(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) { for (w in words) Chip(w, false) { pick(w) } }
    }
    val changed = RecentChanges(recentStore(context), me.syncId).ids.mapNotNull { id -> hits.firstOrNull { it.row.id == id } }
    if (changed.isNotEmpty()) SetGroup(tr("Recently changed")) {
        changed.forEachIndexed { i, h ->
            if (i > 0) SetBetween()
            SetLine(tr(h.row.label), listOfNotNull(tr(h.page.label), catalog.stands(h.row.id)).joinToString(" · ")) { go(h) }
        }
    }
}
