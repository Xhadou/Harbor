package app.harbor.phone.sources

import app.harbor.core.debrid.DebridCenter
import app.harbor.core.debrid.DebridHttp
import app.harbor.core.downloads.DownloadCenter
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.picker.Addon
import app.harbor.phone.player.PlaybackRequest
import app.harbor.tv.DirectoryAddon
import app.harbor.tv.Meta
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import okhttp3.OkHttpClient

/**
 * What finding and opening sources asks of the app around it, all of it for the profile that is on. As it stands
 * here there are no addons and nothing plays, which is what the gallery and the tests begin with.
 */
open class SourceHost {
    /** The profile's synced settings, by the Mac's names; `SourceCenter.flag` fills in what they leave out. */
    open val settings: JsonObject? get() = null
    /** The profile, by its sync id. */
    open val profile: String? get() = null
    open val kid: Boolean get() = false
    /** In the profile's order. */
    open val addons: List<Addon> get() = emptyList()
    /** What starts by itself is to spare mobile data. */
    open val sparesData: Boolean get() = false
    /** Returns once the profile's addons are known, or can't be. */
    open suspend fun addonsKnown() {}
    open val debrids: DebridCenter by lazy { DebridCenter(CoroutineScope(SupervisorJob()), { null }, { null }, DebridHttp(OkHttpClient())) }
    /** Null where nothing can be saved. */
    open val downloads: DownloadCenter? get() = null

    /** The title's page, with its videos; null where it can't be had. */
    open suspend fun meta(title: Meta): Meta? = null
    /** Films or shows ("movie", "series") of that name. */
    open suspend fun search(type: String, words: String): List<Meta> = emptyList()
    /** A setting changed by hand. */
    open fun change(field: String, value: JsonElement) {}

    /** Installs the addon at `link`, however it was written. What to say: why it wasn't, or that it finds no streams. */
    open suspend fun addSource(link: String): Added = Added(false, null)
    data class Added(val added: Boolean, val words: String?)
    /** Addons that find sources, for a profile that has none; empty where there is nobody to ask for them. */
    open suspend fun offers(): List<DirectoryAddon> = emptyList()
    /** Why this profile may not add an addon; null where it may. */
    open val addonsRefused: String? get() = null
    open fun switchProfile() {}

    /** The saved film that is up, whose file may not go. */
    open var playing: String?
        get() = null
        set(_) {}
    /** The player, over whatever is open. */
    open fun play(r: PlaybackRequest) {}
    /** A finished download, from its file. */
    open fun play(saved: DownloadItem, fromStart: Boolean = false) {}
}
