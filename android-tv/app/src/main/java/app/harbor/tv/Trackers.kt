package app.harbor.tv

import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/*
 * Trakt and Simkl on the TV: connected here with a code shown on screen (as the Mac's Settings
 * do), and told what's playing (the Mac's scrobble-hook.ts). MyAnimeList and AniList arrive
 * only from the Mac, and are told an anime's episode progress (AnimeLists.kt). Each profile
 * uses its own or the primary's (see Trackers). Tokens never go in a log.
 */

/** `anime`: connected only on the Mac, and given list progress rather than scrobbles. */
enum class Tracker(val label: String, val site: String, val key: String, val anime: Boolean = false) {
    Trakt("Trakt", "auth.trakt.tv/activate", "harbor.trakt.session.v1"),
    Simkl("Simkl", "simkl.com/pin", "harbor.simkl.session.v1"),
    Mal("MyAnimeList", "myanimelist.net", "harbor.mal.session.v1", anime = true),
    AniList("AniList", "anilist.co", "harbor.anilist.session.v1", anime = true),
}

@Serializable
data class TrackerSession(
    val access: String, val refresh: String? = null, val expiresAt: Long = 0, val username: String? = null,
    /** AniList's account id, which its stored shape carries. */
    val userId: Long? = null,
)

/** This fork's own Trakt app (src/lib/trakt/config.ts has the same). It has no secret. */
private const val TRAKT_CLIENT_ID = "CQlkYr2ZizfUEaa4MAnW_dGxMbtwG_Vhwbr8UwN66FQ"

/** A sign-in as the vault carries it: when it last changed, and the Mac's stored value (null: disconnected). */
data class SigninEntry(val t: Long, val v: String?)

/** The Mac's stored shapes (trakt/, simkl/, mal/ and anilist/session.ts); Trakt's times in seconds, MAL's and AniList's in ms. */
internal object MacSession {
    fun encode(t: Tracker, s: TrackerSession, nowMs: Long = System.currentTimeMillis()): String = when (t) {
        Tracker.Trakt -> buildJsonObject {
            put("app", TRAKT_CLIENT_ID)
            put("accessToken", s.access)
            put("refreshToken", s.refresh.orEmpty())
            put("createdAt", nowMs / 1000)
            put("expiresIn", ((s.expiresAt - nowMs) / 1000).coerceAtLeast(0))
            put("username", s.username)
        }
        Tracker.Simkl -> buildJsonObject { put("accessToken", s.access); put("username", s.username) }
        Tracker.Mal -> buildJsonObject {
            put("accessToken", s.access)
            put("refreshToken", s.refresh.orEmpty())
            put("createdAt", nowMs)
            put("expiresAt", s.expiresAt)
            put("userName", s.username ?: "unknown")
        }
        Tracker.AniList -> buildJsonObject {
            put("accessToken", s.access)
            put("createdAt", nowMs)
            put("expiresAt", s.expiresAt)
            put("userId", s.userId ?: 0)
            put("userName", s.username ?: "unknown")
        }
    }.toString()

    fun decode(t: Tracker, value: String): TrackerSession? = runCatching {
        val o = Parser.parseToJsonElement(value).jsonObject
        fun str(k: String) = o[k]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
        val access = str("accessToken") ?: return null
        when (t) {
            Tracker.Trakt -> {
                // Tokens issued to another Trakt app don't work with ours (session.ts).
                if (str("app") != TRAKT_CLIENT_ID) return null
                val created = o["createdAt"]?.jsonPrimitive?.longOrNull ?: 0
                val expiresIn = o["expiresIn"]?.jsonPrimitive?.longOrNull ?: 0
                TrackerSession(access, str("refreshToken"), (created + expiresIn) * 1000, str("username"))
            }
            Tracker.Simkl -> TrackerSession(access, username = str("username"))
            // The Mac drops a session missing any of these (isAuthenticated also wants it unexpired).
            Tracker.Mal -> TrackerSession(
                access, str("refreshToken") ?: return null, o["expiresAt"]?.jsonPrimitive?.longOrNull ?: return null, str("userName"),
            )
            Tracker.AniList -> TrackerSession(
                access, expiresAt = o["expiresAt"]?.jsonPrimitive?.longOrNull ?: return null, username = str("userName"),
                userId = o["userId"]?.jsonPrimitive?.longOrNull ?: return null,
            )
        }
    }.getOrNull()
}

/** What's playing, as the trackers name it: a film, or an episode of a show, by IMDb or TMDB id. */
data class ScrobbleTarget(val imdb: String?, val tmdb: Long?, val movie: Boolean, val season: Int? = null, val episode: Int? = null) {
    companion object {
        /** From a playback's ids: `tt123` or `tmdb:movie:5` for a film, `tt123:1:2` for an episode. */
        fun of(type: String, id: String, videoId: String): ScrobbleTarget? {
            val imdb = id.takeIf { it.startsWith("tt") }?.substringBefore(':') ?: videoId.takeIf { it.startsWith("tt") }?.substringBefore(':')
            val tmdb = Regex("^tmdb:(?:movie|tv):(\\d+)").find(id)?.groupValues?.get(1)?.toLongOrNull()
            if (imdb == null && tmdb == null) return null
            if (type == "movie") return ScrobbleTarget(imdb, tmdb, movie = true)
            val parts = videoId.split(':')
            val season = parts.getOrNull(parts.size - 2)?.toIntOrNull() ?: return null
            val episode = parts.lastOrNull()?.toIntOrNull() ?: return null
            return ScrobbleTarget(imdb, tmdb, movie = false, season = season, episode = episode)
        }
    }
}

/** A code to type on another device, and how to keep asking whether it was. */
class DeviceCode(val tracker: Tracker, val userCode: String, val url: String, val deviceCode: String, val intervalSec: Int, val expiresAt: Long)

/**
 * Each profile's Trakt and Simkl, and where each profile takes them from: its own, or the
 * primary profile's (account-signins.ts on the Mac). A profile using its own gets its own
 * history and recommendations. Both travel in each profile's vault, newest change winning;
 * `changed` is told which profile changed here, so its vault hears of it.
 */
class Trackers(
    private val prefs: SharedPreferences,
    private val version: String,
    private val primary: () -> String? = { null },
    private val changed: (profile: String) -> Unit = {},
) {
    /** Bumped on every change, so Settings redraws. */
    private var rev by mutableIntStateOf(0)

    // ------------------------------------------------------------ stored

    private fun readMap(key: String): Map<String, Map<String, SigninEntry>> = runCatching {
        Parser.parseToJsonElement(prefs.getString(key, null) ?: return emptyMap()).jsonObject.mapNotNull { (p, m) ->
            val inner = (m as? JsonObject)?.mapNotNull { (k, e) ->
                val o = e as? JsonObject ?: return@mapNotNull null
                val t = o["t"]?.jsonPrimitive?.longOrNull ?: return@mapNotNull null
                k to SigninEntry(t, o["v"]?.jsonPrimitive?.contentOrNull)
            }?.toMap() ?: return@mapNotNull null
            p to inner
        }.toMap()
    }.getOrDefault(emptyMap())

    private fun writeMap(key: String, all: Map<String, Map<String, SigninEntry>>) {
        val doc = buildJsonObject {
            all.forEach { (p, m) -> putJsonObject(p) { m.forEach { (k, e) -> putJsonObject(k) { put("t", e.t); put("v", e.v) } } } }
        }
        prefs.edit().putString(key, doc.toString()).apply()
        rev++
    }

    private fun signins(): Map<String, Map<String, SigninEntry>> { adoptEarlier(); return readMap(SIGNINS) }
    private fun choices(): Map<String, Map<String, SigninEntry>> = readMap(SOURCES)

    // ------------------------------------------------------------ choices

    /** "own" or "primary": where `profile` takes `item` (a sign-in or a key's settings field) from. */
    fun source(profile: String, item: String): String {
        rev
        val main = primary() ?: return "own"
        if (profile == main) return "own"
        // Without a choice: the primary's, as for every profile from before choices existed.
        return choices()[profile]?.get(item)?.v?.takeIf { it == "own" || it == "primary" } ?: "primary"
    }

    @Synchronized fun setSource(profile: String, item: String, v: String) {
        if (source(profile, item) == v) return
        val all = choices().toMutableMap()
        all[profile] = (all[profile] ?: emptyMap()) + (item to SigninEntry(System.currentTimeMillis(), v))
        writeMap(SOURCES, all)
        changed(profile)
    }

    /** Whose copy `profile` uses. */
    internal fun serving(profile: String, t: Tracker): String =
        if (source(profile, t.key) == "primary") primary() ?: profile else profile

    fun primaryHas(t: Tracker): Boolean = primary()?.let { p -> signins()[p]?.get(t.key)?.v != null } == true

    // ------------------------------------------------------------ sync

    /** What the profile itself holds, and its choices, with when each changed. */
    @Synchronized fun entries(profile: String): Map<String, SigninEntry> = signins()[profile].orEmpty()
    @Synchronized fun choicesOf(profile: String): Map<String, SigninEntry> = choices()[profile].orEmpty()

    /**
     * Takes every sign-in and choice of the profile that changed later elsewhere. Returns
     * whether this TV holds any that changed later here, which the vault should then hear of.
     */
    @Synchronized fun merge(profile: String, incoming: Map<String, SigninEntry>, incomingChoices: Map<String, SigninEntry>): Boolean {
        fun one(key: String, theirs: Map<String, SigninEntry>, only: Set<String>?): Boolean {
            val all = readMap(key).toMutableMap()
            val mine = (all[profile] ?: emptyMap()).toMutableMap()
            var took = false
            for ((k, e) in theirs) {
                if (only != null && k !in only) continue
                if ((mine[k]?.t ?: -1) < e.t) { mine[k] = e; took = true }
            }
            if (took) { all[profile] = mine; writeMap(key, all) }
            return mine.any { (k, e) -> (only == null || k in only) && e.t > (theirs[k]?.t ?: -1) }
        }
        adoptEarlier()
        val signinsNewer = one(SIGNINS, incoming, Tracker.entries.map { it.key }.toSet())
        val choicesNewer = one(SOURCES, incomingChoices, null)
        return signinsNewer || choicesNewer
    }

    // ------------------------------------------------------------ the connections

    /** The connection the profile uses: its own, or the primary's. */
    fun session(profile: String, t: Tracker): TrackerSession? {
        rev
        return signins()[serving(profile, t)]?.get(t.key)?.v?.let { MacSession.decode(t, it) }
    }

    /**
     * `quiet`: the tracker refused this TV's copy, often because another device refreshed first
     * and holds the live token. Cleared here only, keeping its old time, so the newer one from
     * the vault replaces it (account-signins.ts expireQuietly).
     */
    @Synchronized internal fun save(owner: String, t: Tracker, s: TrackerSession?, quiet: Boolean = false) {
        val all = signins().toMutableMap()
        val mine = (all[owner] ?: emptyMap()).toMutableMap()
        mine[t.key] = SigninEntry(if (quiet) mine[t.key]?.t ?: 0 else System.currentTimeMillis(), s?.let { MacSession.encode(t, it) })
        all[owner] = mine
        writeMap(SIGNINS, all)
        if (!quiet) changed(owner)
    }

    /** Disconnects the profile's own connection; one it takes from the primary isn't its to end. */
    fun disconnect(profile: String, t: Tracker) {
        if (source(profile, t.key) == "own") save(profile, t, null)
    }

    /**
     * Connections kept before profiles chose: per profile (`tracker.<name>.<profile>`), each its
     * profile's own, then for the whole account (today's first build), the primary's. Kept as the
     * oldest possible change, so any from the vault wins.
     */
    @Volatile private var adopted = false

    @Synchronized private fun adoptEarlier() {
        if (adopted) return
        val perProfile = prefs.all.keys.filter { it.startsWith("tracker.") }
        val accountWide = prefs.getString(ACCOUNT_WIDE, null)
        val main = primary()
        if (perProfile.isEmpty() && accountWide == null) { adopted = true; return }
        if (perProfile.isEmpty() && main == null) return
        val all = readMap(SIGNINS).toMutableMap()
        fun adopt(profile: String, t: Tracker, value: String?) {
            if (value == null) return
            val mine = (all[profile] ?: emptyMap()).toMutableMap()
            if (mine.containsKey(t.key)) return
            mine[t.key] = SigninEntry(1, value)
            all[profile] = mine
        }
        for (k in perProfile) {
            val t = Tracker.entries.firstOrNull { k.startsWith("tracker.${it.name.lowercase()}.") } ?: continue
            val profile = k.removePrefix("tracker.${t.name.lowercase()}.").takeIf { it != "device" } ?: main ?: continue
            val s = prefs.getString(k, null)?.let { runCatching { Parser.decodeFromString<TrackerSession>(it) }.getOrNull() }
            adopt(profile, t, s?.let { MacSession.encode(t, it) })
        }
        if (accountWide != null && main != null) runCatching {
            Parser.parseToJsonElement(accountWide).jsonObject.forEach { (k, e) ->
                val t = Tracker.entries.firstOrNull { it.key == k } ?: return@forEach
                adopt(main, t, (e as? JsonObject)?.get("v")?.jsonPrimitive?.contentOrNull)
            }
        }
        val e = prefs.edit()
        perProfile.forEach { e.remove(it) }
        if (main != null) e.remove(ACCOUNT_WIDE)
        e.apply()
        writeMap(SIGNINS, all)
    }

    /** The code to show, from the tracker. */
    suspend fun deviceCode(t: Tracker): DeviceCode {
        val now = System.currentTimeMillis()
        return when (t) {
            Tracker.Trakt -> {
                val (code, body) = call("POST", "$TRAKT_AUTH/oauth/device/code", buildJsonObject { put("client_id", TRAKT_CLIENT_ID) }, emptyMap())
                check(code == 200) { "Trakt didn't give a code (HTTP $code)" }
                val o = Parser.parseToJsonElement(body).jsonObject
                DeviceCode(
                    t, o.str("user_code")!!, o.str("verification_url")?.removePrefix("https://") ?: t.site, o.str("device_code")!!,
                    o.num("interval")?.toInt() ?: 5, now + (o.num("expires_in") ?: 600) * 1000,
                )
            }
            Tracker.Simkl -> {
                val (code, body) = call("GET", simkl("/oauth/pin"), null, simklHeaders())
                check(code == 200) { "Simkl didn't give a code (HTTP $code)" }
                val o = Parser.parseToJsonElement(body).jsonObject
                val user = o.str("user_code")!!
                DeviceCode(t, user, t.site, user, o.num("interval")?.toInt() ?: 5, now + (o.num("expires_in") ?: 900) * 1000)
            }
            Tracker.Mal, Tracker.AniList -> error("${t.label} is connected on the Mac")
        }
    }

    /**
     * Asks until the code is typed in, runs out or is refused; on success the session is saved
     * as the profile's own (connecting here is choosing its own). Returns why not, or null when connected.
     */
    suspend fun await(profile: String, d: DeviceCode): String? {
        var interval = d.intervalSec.coerceAtLeast(1)
        while (System.currentTimeMillis() < d.expiresAt) {
            delay(interval * 1000L)
            val got = runCatching {
                when (d.tracker) {
                    Tracker.Trakt -> {
                        val (code, body) = call("POST", "$TRAKT_AUTH/oauth/device/token", buildJsonObject { put("code", d.deviceCode); put("client_id", TRAKT_CLIENT_ID) }, emptyMap())
                        when (code) {
                            200 -> traktSession(body)
                            429 -> { interval += 5; null }
                            410 -> return "The code ran out. Try again."
                            418 -> return "Trakt was told no."
                            else -> null
                        }
                    }
                    Tracker.Simkl -> {
                        val (code, body) = call("GET", simkl("/oauth/pin/${d.deviceCode}"), null, simklHeaders())
                        val o = if (code == 200) Parser.parseToJsonElement(body).jsonObject else null
                        if (o?.str("result") == "OK") o.str("access_token")?.let { TrackerSession(it) } else null
                    }
                    Tracker.Mal, Tracker.AniList -> return "${d.tracker.label} is connected on the Mac."
                }
            }.getOrNull() ?: continue
            if (source(profile, d.tracker.key) != "own") setSource(profile, d.tracker.key, "own")
            save(profile, d.tracker, got.copy(username = runCatching { username(d.tracker, got) }.getOrNull()))
            return null
        }
        return "The code ran out. Try again."
    }

    private suspend fun username(t: Tracker, s: TrackerSession): String? = when (t) {
        Tracker.Trakt -> call("GET", "$TRAKT_API/users/me", null, traktHeaders(s)).let { (code, body) ->
            if (code == 200) Parser.parseToJsonElement(body).jsonObject.str("username") else null
        }
        Tracker.Simkl -> call("POST", simkl("/users/settings"), buildJsonObject { }, simklHeaders(s)).let { (code, body) ->
            if (code == 200) Parser.parseToJsonElement(body).jsonObject["user"]?.jsonObject?.str("name") else null
        }
        Tracker.Mal, Tracker.AniList -> s.username
    }

    /**
     * Tells the tracker a playback started, paused or stopped at `progress` percent. Never
     * throws: a tracker that's down must not touch playback.
     */
    suspend fun scrobble(profile: String, t: Tracker, action: String, target: ScrobbleTarget, progress: Double) {
        if (t.anime) return
        var s = session(profile, t) ?: return
        val owner = serving(profile, t)
        val p = progress.coerceIn(0.0, 100.0).let { Math.round(it * 100) / 100.0 }
        val body = buildJsonObject {
            put("progress", p)
            val ids = buildJsonObject { target.imdb?.let { put("imdb", it) }; target.tmdb?.let { put("tmdb", it) } }
            if (target.movie) putJsonObject("movie") { put("ids", ids) }
            else {
                putJsonObject("show") { put("ids", ids) }
                putJsonObject("episode") { put("season", target.season); put("number", target.episode) }
            }
        }
        runCatching {
            when (t) {
                Tracker.Trakt -> {
                    if (s.refresh != null && s.expiresAt - System.currentTimeMillis() < TRAKT_REFRESH_MS) s = refreshTrakt(owner, s) ?: s
                    var code = call("POST", "$TRAKT_API/scrobble/$action", body, traktHeaders(s)).first
                    if (code == 401) refreshTrakt(owner, s)?.let { code = call("POST", "$TRAKT_API/scrobble/$action", body, traktHeaders(it)).first }
                    log(t, action, code)
                }
                Tracker.Simkl -> log(t, action, call("POST", simkl("/scrobble/$action"), body, simklHeaders(s)).first)
                Tracker.Mal, Tracker.AniList -> Unit
            }
        }.onFailure { android.util.Log.w("HarborTV", "${t.label} $action failed: ${it.javaClass.simpleName}") }
    }

    private fun log(t: Tracker, action: String, code: Int) {
        // 409 on a stop: already recorded, which is what was wanted.
        if (code !in 200..299 && !(action == "stop" && code == 409)) android.util.Log.w("HarborTV", "${t.label} $action: HTTP $code")
        else android.util.Log.i("HarborTV", "${t.label} $action recorded")
    }

    /** A new Trakt token for the old (it rotates); a refused one is cleared here only. */
    private suspend fun refreshTrakt(owner: String, s: TrackerSession): TrackerSession? {
        val refresh = s.refresh ?: return null
        val request = buildJsonObject {
            put("refresh_token", refresh); put("client_id", TRAKT_CLIENT_ID)
            put("redirect_uri", "urn:ietf:wg:oauth:2.0:oob"); put("grant_type", "refresh_token")
        }
        val (code, body) = call("POST", "$TRAKT_AUTH/oauth/token", request, emptyMap())
        if (code == 400 || code == 401) { save(owner, Tracker.Trakt, null, quiet = true); return null }
        if (code != 200) return null
        return traktSession(body).copy(username = s.username).also { save(owner, Tracker.Trakt, it) }
    }

    private fun traktSession(body: String): TrackerSession {
        val o = Parser.parseToJsonElement(body).jsonObject
        val created = o.num("created_at") ?: (System.currentTimeMillis() / 1000)
        return TrackerSession(o.str("access_token")!!, o.str("refresh_token"), (created + (o.num("expires_in") ?: 0)) * 1000)
    }

    private fun traktHeaders(s: TrackerSession) = mapOf(
        "trakt-api-version" to "2", "trakt-api-key" to TRAKT_CLIENT_ID, "Authorization" to "Bearer ${s.access}",
    )

    private fun simklHeaders(s: TrackerSession? = null) = buildMap {
        put("simkl-api-key", SIMKL_CLIENT_ID)
        put("User-Agent", "Harbor/$version (+$HARBOR)")
        s?.let { put("Authorization", "Bearer ${it.access}") }
    }

    private fun simkl(path: String) = "$SIMKL_API$path?client_id=$SIMKL_CLIENT_ID&app-name=harbor&app-version=$version"

    /** The status and body of a request; a JSON body when `json` is given. */
    private suspend fun call(method: String, url: String, json: JsonObject?, headers: Map<String, String>): Pair<Int, String> = withContext(Dispatchers.IO) {
        val b = Request.Builder().url(url)
        headers.forEach { (k, v) -> b.header(k, v) }
        if (json != null) b.method(method, json.toString().toRequestBody("application/json".toMediaType())) else b.method(method, null)
        Net.client.newCall(b.build()).execute().use { it.code to (it.body?.string() ?: "") }
    }

    private fun JsonObject.str(k: String) = this[k]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
    private fun JsonObject.num(k: String) = this[k]?.jsonPrimitive?.longOrNull

    companion object {
        private const val SIGNINS = "signins.v2"
        private const val SOURCES = "signinSources"
        /** Today's first build kept one copy for the account (Trakt and Simkl only). */
        private const val ACCOUNT_WIDE = "signins"
        private const val TRAKT_API = "https://api.trakt.tv"
        /** Sign-in calls only; everything else stays on the API host. */
        private const val TRAKT_AUTH = "https://auth.trakt.tv"
        private const val HARBOR = "https://harborcommunity.site"
        private const val SIMKL_API = "https://api.simkl.com"
        private const val SIMKL_CLIENT_ID = "9609ef0a6051b6fdcf3290fd962fd65e0f8e969c942555410cffd37afca91997"
        /**
         * Refreshed in its last day. A token lasts 7 days, and each refresh spends the refresh
         * token the profile's other devices hold.
         */
        private const val TRAKT_REFRESH_MS = 24L * 3600 * 1000
    }
}

/**
 * One playback's scrobbles (scrobble-hook.ts): start when it plays, pause when it stops, and at
 * the end a stop (watched) from 90% on, else a pause that other devices can resume from. Clips
 * under 150 s aren't sent.
 */
class Scrobbler(private val send: (action: String, progress: Double) -> Unit) {
    private var last: String? = null

    private fun pct(pos: Long, dur: Long) = pos * 100.0 / dur

    fun playing(pos: Long, dur: Long) {
        if (dur < STUB_MS || last == "start") return
        last = "start"; send("start", pct(pos, dur))
    }

    fun paused(pos: Long, dur: Long) {
        if (dur < STUB_MS || last != "start") return
        last = "pause"; send("pause", pct(pos, dur))
    }

    /** The end of this playback: the video ended, or the player was left. */
    fun finished(pos: Long, dur: Long) {
        if (dur < STUB_MS || last == null || last == "stop") return
        val p = pct(pos, dur)
        if (p >= WATCHED_PCT) { last = "stop"; send("stop", 100.0) }
        else if (last == "start") { last = "pause"; send("pause", p) }
    }

    companion object {
        private const val STUB_MS = 150_000L
        const val WATCHED_PCT = 90.0
    }
}
