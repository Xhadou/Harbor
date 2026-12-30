package app.harbor.phone.sources

import android.content.SharedPreferences
import androidx.compose.runtime.snapshotFlow
import app.harbor.core.base.tr
import app.harbor.core.debrid.DebridCenter
import app.harbor.core.downloads.DownloadCenter
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.picker.Addon
import app.harbor.core.picker.Store
import app.harbor.phone.base.ProfileParts
import app.harbor.phone.base.settingsNow
import app.harbor.phone.downloads.PhoneDownloads
import app.harbor.phone.player.PlaybackRequest
import app.harbor.phone.usage.UsageDesk
import app.harbor.tv.AddonManager
import app.harbor.tv.DirectoryAddon
import app.harbor.tv.Meta
import app.harbor.tv.Stremio
import java.net.URLEncoder
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** The profile that is on, its settings and addons, and the phone's own pages. */
class AppSourceHost(private val mine: ProfileParts) : SourceHost() {
    private val all get() = mine.all
    private val model get() = all.app
    override val debrids: DebridCenter get() = all.debrid
    override val settings: JsonObject? get() = model.settingsNow
    override val profile: String? get() = model.active?.syncId
    override val kid: Boolean get() = model.kid
    override val sparesData: Boolean get() = UsageDesk.get(all.context).spares
    override val downloads: DownloadCenter get() = PhoneDownloads.get(all.context).center

    private var read: Pair<List<JsonObject>, List<Addon>>? = null
    override val addons: List<Addon> get() {
        val list = all.collection
        // The list is made anew each time, of the same addons.
        read?.takeIf { (was) -> was.size == list.size && was.indices.all { was[it] === list[it] } }?.let { return it.second }
        return list.mapNotNull(Addon::of).also { read = list to it }
    }

    override suspend fun addonsKnown() {
        withTimeoutOrNull(10_000) {
            // Without internet at the start they are asked for again now.
            if (mine.addonsRead && all.collection.isEmpty()) all.readAddons() else snapshotFlow { mine.addonsRead }.first { it }
        }
    }

    override suspend fun meta(title: Meta): Meta? = model.titleMeta(all.addons, title.type, title.id, title.name)
    override suspend fun search(type: String, words: String): List<Meta> =
        Stremio.titles(type, "top/search=" + URLEncoder.encode(words, "UTF-8").replace("+", "%20"))

    override fun change(field: String, value: JsonElement) = model.setSetting(field to value)

    override val addonsRefused: String? get() =
        if (model.active?.shareWith == null) null else tr("Addons and their install links are restricted to the primary profile.")

    override suspend fun addSource(link: String): Added {
        val url = AddonManager.normalise(link) ?: return Added(false, tr("Paste a stremio:// link or an https://…/manifest.json URL."))
        val desk = model.addonDesk
        val found = desk.look(url) ?: return Added(false, tr("Couldn't read that addon URL."))
        if (desk.account == null) desk.read()
        desk.install(found) ?: return Added(false, tr("Install failed."))
        if (!desk.isOn(url)) desk.turn(url, true)
        val gives = Addon.of(found)?.givesStreams == true
        return Added(true, if (gives) null else tr("{name} was added, but it does not find streams. Add one that does.", "name" to AddonManager.nameOf(found)))
    }

    override suspend fun offers(): List<DirectoryAddon> = model.addonDirectory.sources(model.addonDesk.all.mapNotNull(AddonManager::idOf).toSet())

    override var playing: String?
        get() = PhoneDownloads.get(all.context).playing
        set(path) { PhoneDownloads.get(all.context).playing = path }
    override fun switchProfile() { all.way.startOver(); model.switchProfile() }
    override fun play(r: PlaybackRequest) { all.way.film = r }
    override fun play(saved: DownloadItem, fromStart: Boolean) = play(SourceOpener.saved(saved, downloads.offlineMeta(saved), if (fromStart) 0 else null))
}

/** What outlives the app in a file of small values. */
class PreferencesStore(private val prefs: SharedPreferences) : Store {
    override fun string(key: String): String? = prefs.getString(key, null)
    override fun set(key: String, value: String) = prefs.edit().putString(key, value).apply()
    override fun remove(key: String) = prefs.edit().remove(key).apply()
}
