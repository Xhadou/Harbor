package app.harbor.tv

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.DelicateCoroutinesApi
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.GlobalScope
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

sealed interface Screen {
    data object Login : Screen
    data object Home : Screen
    data object Who : Screen
    data object HarborLogin : Screen
    /** `setting` = choosing a new PIN for the profile instead of unlocking it. */
    data class Pin(val profile: TvProfile, val setting: Boolean) : Screen
    data class Detail(val type: String, val id: String, val name: String, val poster: String?, val resumeVideo: String? = null) : Screen
    data class Play(val url: String, val title: String, val type: String, val id: String, val name: String, val poster: String?, val videoId: String) : Screen
}

class Row(val title: String, val items: List<Meta>)

@OptIn(DelicateCoroutinesApi::class)
class AppModel(app: Application) : AndroidViewModel(app) {
    private val prefs = app.getSharedPreferences("harbor", 0)
    private var authKey: String? = prefs.getString("authKey", null)

    val harbor = HarborAccount(prefs)
    val pins = PinStore(prefs)
    var profiles by mutableStateOf(harbor.cachedRoster())
    var active by mutableStateOf<TvProfile?>(null)
    var rosterLoading by mutableStateOf(false)

    // Who's watching comes first on every launch once Harbor has told us who lives here.
    val stack = mutableStateListOf<Screen>(
        when {
            profiles.isNotEmpty() || harbor.signedIn -> Screen.Who
            authKey == null -> Screen.Login
            else -> Screen.Home
        },
    )
    val screen: Screen get() = stack.last()

    /** Posters for the opening's wall, from the last Home that loaded, so it never waits on the network. */
    val introPosters: List<String> = prefs.getString("introPosters", null)?.split('\n')?.filter { it.isNotBlank() }.orEmpty()
    var introShowing by mutableStateOf(true)
    var introSkipped by mutableStateOf(false)
    var introArrived by mutableStateOf(false)

    var busy by mutableStateOf(false)
    var error by mutableStateOf<String?>(null)

    var continueWatching by mutableStateOf<List<LibItem>>(emptyList())
    var rows by mutableStateOf<List<Row>>(emptyList())
    private var addons: List<Addon> = emptyList()
    private var library: List<LibItem> = emptyList()

    var meta by mutableStateOf<Meta?>(null)
    var streams by mutableStateOf<List<Stream>?>(null)
    var streamsFor by mutableStateOf<String?>(null)

    init {
        if (authKey != null) loadHome() else viewModelScope.launch {
            // Cinemeta's top lists need no sign-in, so the opening has posters for next launch either way.
            runCatching { withContext(Dispatchers.Default) { Stremio.catalog(Stremio.CINEMETA, "movie", "top") } }
                .onSuccess(::saveIntroPool)
        }
        if (harbor.signedIn) refreshRoster()
    }

    fun refreshRoster() {
        rosterLoading = true
        viewModelScope.launch {
            runCatching { harbor.roster() }.onSuccess { profiles = it }
                .onFailure { android.util.Log.w("HarborTV", "roster failed: $it") }
            rosterLoading = false
        }
    }

    fun signInHarbor(username: String, password: String) {
        if (busy) return
        busy = true
        error = null
        viewModelScope.launch {
            runCatching { harbor.signIn(username.trim(), password); harbor.roster() }
                .onSuccess { profiles = it; stack.clear(); stack.add(Screen.Who) }
                .onFailure { error = it.message ?: "Could not sign in to Harbor" }
            busy = false
        }
    }

    fun signOutHarbor() {
        harbor.signOut()
        profiles = emptyList()
        active = null
        stack.clear()
        stack.add(if (authKey == null) Screen.Login else Screen.Home)
    }

    /** Picks a profile; one with a PIN asks for it first. */
    fun choose(p: TvProfile) {
        if (pins.has(p.syncId)) push(Screen.Pin(p, false)) else enter(p)
    }

    fun enter(p: TvProfile) {
        active = p
        stack.clear()
        stack.add(if (authKey == null) Screen.Login else Screen.Home)
    }

    fun switchProfile() {
        stack.clear()
        stack.add(Screen.Who)
    }

    fun push(s: Screen) { stack.add(s) }
    fun back(): Boolean {
        if (stack.size <= 1) return false
        stack.removeAt(stack.lastIndex)
        return true
    }

    fun signIn(email: String, password: String) {
        if (busy) return
        busy = true
        error = null
        viewModelScope.launch {
            runCatching { Stremio.login(email.trim(), password) }
                .onSuccess {
                    authKey = it
                    prefs.edit().putString("authKey", it).apply()
                    stack.clear()
                    stack.add(Screen.Home)
                    loadHome()
                }
                .onFailure { error = it.message ?: "Could not sign in" }
            busy = false
        }
    }

    fun signOut() {
        authKey = null
        prefs.edit().remove("authKey").apply()
        continueWatching = emptyList()
        rows = emptyList()
        stack.clear()
        stack.add(Screen.Login)
    }

    private fun saveIntroPool(metas: List<Meta>) {
        val pool = metas.mapNotNull { it.poster }.distinct().take(35)
        if (pool.size >= 14) prefs.edit().putString("introPosters", pool.joinToString("\n")).apply()
    }

    fun loadHome() {
        val key = authKey ?: return
        viewModelScope.launch {
            // Parsed off the main thread: these land while the opening is still moving.
            val lib = async(Dispatchers.Default) { runCatching { Stremio.library(key) }.getOrDefault(emptyList()) }
            val add = async(Dispatchers.Default) { runCatching { Stremio.addons(key) }.getOrDefault(emptyList()) }
            val movies = async(Dispatchers.Default) { runCatching { Stremio.catalog(Stremio.CINEMETA, "movie", "top") }.getOrDefault(emptyList()) }
            val series = async(Dispatchers.Default) { runCatching { Stremio.catalog(Stremio.CINEMETA, "series", "top") }.getOrDefault(emptyList()) }
            library = lib.await()
            android.util.Log.i("HarborTV", "library ${library.size} items, ${library.count { it.inProgress }} in progress, ${library.count { it.removed }} removed")
            addons = add.await()
            continueWatching = library.filter { it.inProgress }
                .sortedByDescending { it._mtime }
                .take(20)
            val saved = library.filter { !it.removed && !it.temp }.sortedByDescending { it._mtime }
                .map { Meta(id = it._id, type = it.type, name = it.name, poster = it.poster) }
            rows = listOf(Row("Your library", saved), Row("Popular movies", movies.await()), Row("Popular series", series.await()))
                .filter { it.items.isNotEmpty() }
            saveIntroPool(movies.await() + series.await())
        }
    }

    fun openDetail(d: Screen.Detail) {
        meta = null
        streams = null
        streamsFor = null
        push(d)
        viewModelScope.launch {
            runCatching { Stremio.meta(addons, d.type, d.id, d.name) }
                .onSuccess { meta = it }
                .onFailure { android.util.Log.w("HarborTV", "meta ${d.type}/${d.id} failed: $it") }
        }
    }

    /** Streams for a title, or for one episode of a series (its video id). */
    fun loadStreams(type: String, videoId: String) {
        streamsFor = videoId
        streams = null
        viewModelScope.launch {
            val device = Device.profile
            streams = runCatching { Stremio.streams(addons, type, videoId, device ?: error("no device profile")) }.getOrDefault(emptyList())
        }
    }

    /** Called when playback pauses or the player closes; failures are dropped so playback never stalls. */
    fun saveProgress(p: Screen.Play, offsetMs: Long, durationMs: Long) {
        val key = authKey ?: return
        if (offsetMs < 5_000 || durationMs <= 0) return
        GlobalScope.launch {
            if (runCatching { Stremio.saveProgress(key, p.type, p.id, p.name, p.poster, p.videoId, offsetMs, durationMs) }.isSuccess) {
                runCatching { library = Stremio.library(key); refreshContinue() }
            }
        }
    }

    fun refreshContinue() {
        continueWatching = library.filter { it.inProgress }.sortedByDescending { it._mtime }.take(20)
    }

    fun libraryItem(id: String): LibItem? = library.firstOrNull { it._id == id }
}
