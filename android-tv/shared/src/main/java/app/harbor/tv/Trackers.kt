package app.harbor.tv

import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.titles.SeasonEpisode
import app.harbor.core.titles.aired
import app.harbor.shared.BuildConfig
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.FormBody
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.toRequestBody

/*
 * Trakt and Simkl on the TV: connected here with a code shown on screen (as the Mac's Settings
 * do), and told what's playing (the Mac's scrobble-hook.ts). MyAnimeList and AniList arrive from
 * the Mac or a sign-in done on a phone (Settings), and are told an anime's episode progress
 * (AnimeLists.kt). Each profile uses its own or the primary's (see Trackers). Tokens never go in a log.
 */

/** `anime`: signed in to through a browser (the Mac's, or a phone's), and given list progress rather than scrobbles. */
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

/** This fork's own Simkl app (src/lib/simkl/config.ts has the same). It has no secret. */
internal const val SIMKL_CLIENT_ID = "ab7b56df643be93916033e3d14b8a18ef4a1615fbce7d6fa114382536e46215c"

/** A sign-in as the vault carries it: when it last changed, and the Mac's stored value (null: disconnected). */
data class SigninEntry(val t: Long, val v: String?)

/** The Mac's stored shapes (trakt/, simkl/, mal/ and anilist/session.ts); Trakt's times in seconds, MAL's and AniList's in ms. */
internal object MacSession {
    fun encode(t: Tracker, s: TrackerSession, nowMs: Long = System.currentTimeMillis(), malApp: String = BuildConfig.MAL_CLIENT_ID): String = when (t) {
        Tracker.Trakt -> buildJsonObject {
            put("app", TRAKT_CLIENT_ID)
            put("accessToken", s.access)
            put("refreshToken", s.refresh.orEmpty())
            put("createdAt", nowMs / 1000)
            put("expiresIn", ((s.expiresAt - nowMs) / 1000).coerceAtLeast(0))
            put("username", s.username)
        }
        Tracker.Simkl -> buildJsonObject {
            put("app", SIMKL_CLIENT_ID)
            put("accessToken", s.access)
            put("refreshToken", s.refresh.orEmpty())
            put("expiresAt", s.expiresAt)
            put("username", s.username)
        }
        Tracker.Mal -> buildJsonObject {
            put("app", malApp)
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

    fun decode(t: Tracker, value: String, malApp: String = BuildConfig.MAL_CLIENT_ID): TrackerSession? = runCatching {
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
            Tracker.Simkl -> {
                // Tokens issued to another Simkl app don't work with ours (session.ts).
                if (str("app") != SIMKL_CLIENT_ID) return null
                TrackerSession(
                    access, str("refreshToken") ?: return null, o["expiresAt"]?.jsonPrimitive?.longOrNull ?: return null, str("username"),
                )
            }
            // The Mac drops a session missing any of these (isAuthenticated also wants it unexpired),
            // and one from another MyAnimeList app, whose tokens this app's id can't renew (mal/session.ts).
            Tracker.Mal -> if (malApp.isEmpty() || str("app") != malApp) return null else TrackerSession(
                access, str("refreshToken") ?: return null, o["expiresAt"]?.jsonPrimitive?.longOrNull ?: return null, str("userName"),
            )
            Tracker.AniList -> TrackerSession(
                access, expiresAt = o["expiresAt"]?.jsonPrimitive?.longOrNull ?: return null, username = str("userName"),
                userId = o["userId"]?.jsonPrimitive?.longOrNull ?: return null,
            )
        }
    }.getOrNull()
}

/** An anime's own entry (Kitsu, MyAnimeList, AniList or AniDB), one season counted from 1, as Simkl keeps it; a film has no episode. */
@Serializable
data class AnimeEntry(val scheme: String, val id: Long, val episode: Int? = null) {
    companion object {
        /** `kitsu:42:8` is episode 8 of the entry, `kitsu:42` the entry itself. */
        fun of(id: String): AnimeEntry? {
            val parts = id.split(':')
            if (parts.size < 2 || parts[0] !in listOf("kitsu", "mal", "anilist", "anidb")) return null
            val n = parts[1].toLongOrNull()?.takeIf { it > 0 } ?: return null
            return AnimeEntry(parts[0], n, if (parts.size > 2) parts.last().toIntOrNull() else null)
        }
    }
}

/**
 * What's watched, as the trackers name it: a film, or an episode of a show, by IMDb or TMDB id. An anime
 * counted by its entry has that too: Trakt only knows it by where it aired, Simkl by the entry.
 */
@Serializable
data class ScrobbleTarget(
    val imdb: String?, val tmdb: Long?, val movie: Boolean, val season: Int? = null, val episode: Int? = null, val anime: AnimeEntry? = null,
) {
    private val ids: JsonObject?
        get() = buildJsonObject { imdb?.let { put("imdb", it) }; tmdb?.let { put("tmdb", it) } }
            .takeIf { it.isNotEmpty() && (movie || season != null && episode != null) }

    /** What plays, for `/scrobble`; null where the tracker can't know it. */
    fun body(t: Tracker): JsonObject? = buildJsonObject {
        val a = anime.takeIf { t == Tracker.Simkl }
        val known = a?.let { buildJsonObject { put(it.scheme, it.id) } } ?: ids?.takeUnless { t.anime } ?: return null
        val (season, episode) = if (a != null) 1 to a.episode else season to episode
        if (movie) putJsonObject("movie") { put("ids", known) }
        else {
            putJsonObject(if (a != null) "anime" else "show") { put("ids", known) }
            putJsonObject("episode") { put("season", season); put("number", episode) }
        }
    }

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

        /**
         * [of], with an anime counted by its entry named by that. `imdb` and `aired`: how IMDb knows the title, and
         * where the episode aired there.
         */
        fun named(type: String, id: String, videoId: String, imdb: String? = null, aired: SeasonEpisode? = null): ScrobbleTarget? {
            val film = type == "movie"
            val entry = AnimeEntry.of(videoId) ?: if (film) AnimeEntry.of(id) else null
            if (entry != null && (film || entry.episode != null)) {
                if (film) return ScrobbleTarget(null, null, movie = true, anime = entry.copy(episode = null))
                val show = listOf(id, videoId, imdb).firstOrNull { it?.startsWith("tt") == true }?.substringBefore(':')
                return ScrobbleTarget(show.takeIf { aired != null }, null, movie = false, aired?.season, aired?.episode, entry)
            }
            return of(type, id.takeUnless { AnimeEntry.of(it) != null } ?: imdb ?: id, videoId)?.let { if (it.imdb == null && imdb?.startsWith("tt") == true) it.copy(imdb = imdb) else it }
        }

        /** A film (no episodes) or episodes ticked by hand. */
        fun marked(m: Meta, episodes: List<Pair<Int, Int>>): List<ScrobbleTarget> =
            if (episodes.isEmpty()) listOfNotNull(named(m.type, m.id, m.id, m.imdb_id))
            else episodes.mapNotNull { (s, e) ->
                val video = m.videos.firstOrNull { it.season == s && it.episode == e }
                named("series", if (AnimeEntry.of(m.id) != null) m.id else m.imdb_id ?: m.id, video?.id ?: "${m.id}:$s:$e", m.imdb_id, video?.aired)
            }

        /** The body for `/sync/history`: every film and episode, the episodes under their show and season. */
        internal fun history(all: List<ScrobbleTarget>, t: Tracker, at: Long?): JsonObject? {
            if (t.anime) return null
            fun JsonObjectBuilder.stamp() { at?.let { put("watched_at", Instant.ofEpochMilli(it).truncatedTo(ChronoUnit.SECONDS).toString()) } }
            val films = mutableListOf<JsonObject>()
            val shows = linkedMapOf<JsonObject, MutableList<Pair<Int, Int>>>()
            for (x in all) {
                val a = x.anime.takeIf { t == Tracker.Simkl }
                val ids = a?.let { buildJsonObject { put(it.scheme, it.id) } } ?: x.ids ?: continue
                if (x.movie) films += buildJsonObject { stamp(); put("ids", ids) }
                else shows.getOrPut(ids) { mutableListOf() } += if (a != null) 1 to (a.episode ?: continue) else x.season!! to x.episode!!
            }
            if (films.isEmpty() && shows.isEmpty()) return null
            return buildJsonObject {
                if (films.isNotEmpty()) put("movies", JsonArray(films))
                if (shows.isNotEmpty()) putJsonArray("shows") {
                    for ((ids, episodes) in shows) addJsonObject {
                        put("ids", ids)
                        putJsonArray("seasons") {
                            for ((season, es) in episodes.groupBy({ it.first }, { it.second }).toSortedMap()) addJsonObject {
                                put("number", season)
                                putJsonArray("episodes") { es.forEach { addJsonObject { stamp(); put("number", it) } } }
                            }
                        }
                    }
                }
            }
        }
    }
}

/** A code to type on another device, and how to keep asking whether it was. */
class DeviceCode(val tracker: Tracker, val userCode: String, val url: String, val deviceCode: String, val intervalSec: Int, val expiresAt: Long)

private fun overNetwork(r: Request): Pair<Int, String> =
    Net.client.newCall(r).execute().use { it.code to (it.body?.string() ?: "") }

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
    private val send: (Request) -> Pair<Int, String> = ::overNetwork,
    /** The sign-ins taken from a profile's vault; any other stays there as it is. */
    private val kept: List<String> = usedSignins,
    /** MyAnimeList's id for this build's app; empty where it has none. */
    private val malApp: String = BuildConfig.MAL_CLIENT_ID,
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

    /** Whether `profile` takes `item` from the primary, as far as it is known; also while the role changes hands. */
    fun borrows(profile: String, item: String): Boolean = choicesOf(profile)[item]?.v != "own"

    /**
     * A profile made here starts on sign-ins and keys of its own; a child on the household's keys. As
     * the oldest possible choice, so one made on another device wins.
     */
    @Synchronized fun startFresh(profile: String, kid: Boolean) {
        if (profile == primary()) return
        val all = choices().toMutableMap()
        val own = all[profile].orEmpty()
        all[profile] = (signinItems + if (kid) emptyList() else keyFields).associateWith { SigninEntry(2, "own") } + own
        writeMap(SOURCES, all)
        changed(profile)
    }

    /**
     * The role went from `old` to `next`. A connection is moved, never copied: a token renewed by one
     * copy ends the other. What `next` had of its own it keeps, and so does `old`. `differ`: [KeyHandover]'s.
     */
    fun handOver(old: String, next: String, differ: Set<String>) {
        synchronized(this) {
            val all = signins().toMutableMap()
            val chosen = choices().toMutableMap()
            val t = System.currentTimeMillis()
            val theirs = all[old].orEmpty().toMutableMap()
            val given = all[next].orEmpty().toMutableMap()
            val choice = chosen[old].orEmpty().toMutableMap()
            for (item in kept) {
                val borrowed = chosen[next]?.get(item)?.v != "own"
                choice[item] = SigninEntry(t, if (borrowed) "primary" else "own")
                if (!borrowed) continue
                val v = theirs[item]?.v
                if (v != null || given[item]?.v != null) given[item] = SigninEntry(t, v)
                if (v != null) theirs[item] = SigninEntry(t, null)
            }
            for (f in keyFields) choice[f] = SigninEntry(t, if (f in differ) "own" else "primary")
            all[old] = theirs
            all[next] = given
            chosen[old] = choice
            writeMap(SIGNINS, all)
            writeMap(SOURCES, chosen)
        }
        changed(old)
        changed(next)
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
        val signinsNewer = one(SIGNINS, incoming, kept.toSet())
        val choicesNewer = one(SOURCES, incomingChoices, null)
        return signinsNewer || choicesNewer
    }

    // ------------------------------------------------------------ the connections

    /** The connection the profile uses: its own, or the primary's. */
    fun session(profile: String, t: Tracker): TrackerSession? {
        rev
        return signins()[serving(profile, t)]?.get(t.key)?.v?.let { MacSession.decode(t, it, malApp) }
    }

    /**
     * `quiet`: the tracker refused this TV's copy, often because another device refreshed first
     * and holds the live token. Cleared here only, keeping its old time, so the newer one from
     * the vault replaces it (account-signins.ts expireQuietly).
     */
    internal fun save(owner: String, t: Tracker, s: TrackerSession?, quiet: Boolean = false) =
        keep(owner, t.key, s?.let { MacSession.encode(t, it, malApp = malApp) }, quiet)

    // A sign-in kept beside the four trackers' (PublicMetaDB's), by its key: the profile's own or the primary's.

    internal fun signin(profile: String, key: String): String? { rev; return signins()[holding(profile, key)]?.get(key)?.v }

    internal fun kept(profile: String, key: String): String? { rev; return signins()[profile]?.get(key)?.v }

    internal fun connectOwn(profile: String, key: String, value: String) {
        if (source(profile, key) != "own") setSource(profile, key, "own")
        keep(profile, key, value)
    }

    /** Refused by its service: cleared here only, so that a newer one from another device takes its place. */
    internal fun expire(profile: String, key: String) = keep(holding(profile, key), key, null, quiet = true)

    private fun holding(profile: String, key: String) = if (source(profile, key) == "primary") primary() ?: profile else profile

    @Synchronized internal fun keep(owner: String, key: String, value: String?, quiet: Boolean = false) {
        val all = signins().toMutableMap()
        val mine = (all[owner] ?: emptyMap()).toMutableMap()
        mine[key] = SigninEntry(if (quiet) mine[key]?.t ?: 0 else System.currentTimeMillis(), value)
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

    /** Connections made before this TV had an account: the main profile's, unless the account has its own. */
    @Synchronized fun giveDeviceSigninsTo(main: String) {
        val all = signins().toMutableMap()
        val here = all.remove(DEVICE_PROFILE) ?: return
        all[main] = here.filterValues { it.v != null }.mapValues { (_, e) -> SigninEntry(1, e.v) } + all[main].orEmpty()
        writeMap(SIGNINS, all)
    }

    /** Profiles that are gone: their connections and choices leave this TV. */
    @Synchronized fun forget(profiles: Set<String>) {
        for (key in listOf(SIGNINS, SOURCES)) {
            val all = readMap(key)
            if (all.keys.any { it in profiles }) writeMap(key, all - profiles)
        }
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
                val (code, o) = simklOauth("/oauth2/device", "scope" to "media:read media:write")
                check(code == 200) { "Simkl didn't give a code (HTTP $code)" }
                DeviceCode(
                    t, o.str("user_code")!!, o.str("verification_uri")?.removePrefix("https://") ?: t.site, o.str("device_code")!!,
                    o.num("interval")?.toInt() ?: 5, now + (o.num("expires_in") ?: 900) * 1000,
                )
            }
            Tracker.Mal, Tracker.AniList -> error("${t.label} is connected with a phone, from its page in Settings")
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
                            200 -> (code to body).read().second.session(Tracker.Trakt, null)
                            429 -> { interval += 5; null }
                            410 -> return "The code ran out. Try again."
                            418 -> return "Trakt was told no."
                            else -> null
                        }
                    }
                    Tracker.Simkl -> {
                        val (code, o) = simklOauth(
                            "/oauth2/token",
                            "grant_type" to "urn:ietf:params:oauth:grant-type:device_code", "device_code" to d.deviceCode,
                        )
                        when {
                            code == 200 -> {
                                if ("media:write" !in o.str("scope").orEmpty()) return "Simkl didn't allow recording what you watch."
                                o.session(Tracker.Simkl, null)
                            }
                            o.str("error") == "expired_token" -> return "The code ran out. Try again."
                            o.str("error") == "invalid_client" -> return "Simkl doesn't recognise this app."
                            else -> { if (o.str("error") == "slow_down") interval += 5; null }
                        }
                    }
                    Tracker.Mal, Tracker.AniList -> return "${d.tracker.label} is connected with a phone, from its page in Settings."
                }
            }.getOrNull() ?: continue
            if (source(profile, d.tracker.key) != "own") setSource(profile, d.tracker.key, "own")
            save(profile, d.tracker, got.copy(username = runCatching { username(d.tracker, got) }.getOrNull()))
            return null
        }
        return "The code ran out. Try again."
    }

    /**
     * Keeps a MyAnimeList or AniList sign-in done on a phone as the profile's own, in the shape its
     * Mac stores, so the vault carries it there too. The answer has `access_token`, `refresh_token`,
     * `expires_at` and `username`; AniList's account id, which its shape needs, is asked for.
     * Returns why not, or null when connected.
     */
    suspend fun signedIn(profile: String, t: Tracker, answer: Map<String, String>): String? {
        if (!t.anime) return null
        fun field(k: String) = answer[k]?.trim()?.takeIf { it.isNotEmpty() }
        val access = field("access_token") ?: return "${t.label} didn't finish signing in. Try again."
        // Seconds or milliseconds, whichever was sent: the Mac keeps milliseconds. Without one, an
        // AniList token lasts a year and can't be renewed; MyAnimeList's is renewed when it's due.
        val expires = field("expires_at")?.toLongOrNull()?.let { if (it < 100_000_000_000L) it * 1000 else it }
            ?: (System.currentTimeMillis() + if (t == Tracker.AniList) 365L * 86_400_000 else 3_600_000L)
        var session = TrackerSession(access, field("refresh_token"), expires, field("username"), field("user_id")?.toLongOrNull())
        if (t == Tracker.Mal && session.refresh == null) return "${t.label} didn't finish signing in. Try again."
        if (t == Tracker.AniList && session.userId == null) {
            val query = buildJsonObject { put("query", "query { Viewer { id name } }") }
            val viewer = runCatching {
                val (code, body) = call("POST", "https://graphql.anilist.co", query, mapOf("Authorization" to "Bearer $access", "Accept" to "application/json"))
                if (code == 200) Parser.parseToJsonElement(body).jsonObject["data"]?.jsonObject?.get("Viewer")?.jsonObject else null
            }.getOrNull() ?: return "Couldn't reach AniList. Try again in a moment."
            session = session.copy(userId = viewer.num("id") ?: return "Couldn't reach AniList. Try again in a moment.", username = session.username ?: viewer.str("name"))
        }
        if (t == Tracker.Mal && session.username == null) {
            session = session.copy(username = runCatching {
                val (code, body) = call("GET", "https://api.myanimelist.net/v2/users/@me", null, mapOf("Authorization" to "Bearer $access"))
                if (code == 200) Parser.parseToJsonElement(body).jsonObject.str("name") else null
            }.getOrNull())
        }
        if (source(profile, t.key) != "own") setSource(profile, t.key, "own")
        save(profile, t, session)
        return null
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
        val what = target.body(t) ?: return
        tell(profile, t, "/scrobble/$action", JsonObject(what + ("progress" to JsonPrimitive(Math.round(progress.coerceIn(0.0, 100.0) * 100) / 100.0))), action)
    }

    /**
     * Adds films and episodes ticked by hand to the history of the profile's Trakt and Simkl. Taking a
     * tick back leaves the history alone, as in the other apps.
     */
    suspend fun addWatched(profile: String, all: List<ScrobbleTarget>) {
        for (t in listOf(Tracker.Trakt, Tracker.Simkl)) {
            tell(profile, t, "/sync/history", ScrobbleTarget.history(all, t, System.currentTimeMillis().takeIf { t == Tracker.Simkl }) ?: continue, "history")
        }
    }

    private suspend fun tell(profile: String, t: Tracker, path: String, body: JsonObject, action: String) {
        var s = session(profile, t) ?: return
        val owner = serving(profile, t)
        try {
            when (t) {
                Tracker.Trakt -> {
                    if (s.refresh != null && s.expiresAt - System.currentTimeMillis() < TRAKT_REFRESH_MS) s = renew(owner, t, s) ?: s
                    var code = call("POST", TRAKT_API + path, body, traktHeaders(s)).first
                    if (code == 401) renew(owner, t, s)?.let { code = call("POST", TRAKT_API + path, body, traktHeaders(it)).first }
                    log(t, action, code)
                }
                Tracker.Simkl -> log(t, action, simklPost(owner, s, path, body))
                Tracker.Mal, Tracker.AniList -> Unit
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            android.util.Log.w("HarborTV", "${t.label} $action failed: ${e.javaClass.simpleName}")
        }
    }

    /** What the profile has part-watched at Trakt or Simkl; null where it couldn't be asked. */
    internal suspend fun places(profile: String, t: Tracker): List<TrackerPlace>? {
        if (session(profile, t) == null) return emptyList()
        return when (t) {
            Tracker.Trakt -> askList(profile, t, "/sync/playback?limit=40")?.let(TrackerPlaces::trakt)
            Tracker.Simkl -> askList(profile, t, "/sync/playback?hide_watched=true&limit=40")?.let(TrackerPlaces::simkl)
            Tracker.Mal, Tracker.AniList -> emptyList()
        }
    }

    /** A list as the tracker answered it, null for one that is empty of any; an answer that isn't one (a network's sign-in page) is none. */
    private suspend fun askList(profile: String, t: Tracker, path: String): JsonElement? =
        ask(profile, t, "GET", path)?.let { runCatching { Parser.parseToJsonElement(it) }.getOrNull() }?.takeIf { it is JsonArray || it is JsonNull }

    /** Forgets one place. History, ratings and lists stay as they are. */
    internal suspend fun forget(profile: String, place: TrackerPlace) {
        val id = place.place?.takeIf { p -> p.isNotEmpty() && p.all { it.isLetterOrDigit() } } ?: return
        ask(profile, place.tracker ?: return, "DELETE", "/sync/playback/$id")
    }

    /** The body Trakt or Simkl answered as the profile, its token renewed when due or refused; null where it didn't, or not well. */
    internal suspend fun ask(profile: String, t: Tracker, method: String, path: String): String? = try {
        var s = session(profile, t)!!
        val owner = serving(profile, t)
        suspend fun once(with: TrackerSession) =
            if (t == Tracker.Trakt) call(method, "$TRAKT_API$path", null, traktHeaders(with)) else call(method, simkl(path), null, simklHeaders(with))
        suspend fun renewed() = renew(owner, t, s)
        if (s.expiresAt - System.currentTimeMillis() < RENEW_MS && s.refresh != null) s = renewed() ?: s
        var got = once(s)
        if (got.first == 401) renewed()?.let { got = once(it) }
        if (got.first !in 200..299) android.util.Log.w("HarborTV", "${t.label} $method: HTTP ${got.first}")
        got.second.takeIf { got.first in 200..299 }
    } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
    } catch (e: Exception) {
        android.util.Log.w("HarborTV", "${t.label} $method failed: ${e.javaClass.simpleName}")
        null
    }

    private fun log(t: Tracker, action: String, code: Int) {
        // 409 on a stop: already recorded, which is what was wanted.
        if (code !in 200..299 && !(action == "stop" && code == 409)) android.util.Log.w("HarborTV", "${t.label} $action: HTTP $code")
        else android.util.Log.i("HarborTV", "${t.label} $action recorded")
    }

    private val renewing = ConcurrentHashMap<Pair<String, Tracker>, Mutex>()

    private fun held(owner: String, t: Tracker): TrackerSession? = signins()[owner]?.get(t.key)?.v?.let { MacSession.decode(t, it, malApp) }

    /**
     * A new token in place of `was`, which ran out or was refused. This is the only place one is asked for:
     * Trakt's and MyAnimeList's refresh tokens are spent by it, so two calls at once would end the sign-in.
     * One at a time for each owner and tracker, and a token another call or device got meanwhile is taken over.
     * Null where there is none to be had: a refused one is cleared here only, and where the tracker couldn't
     * be reached the sign-in stays. AniList's can't be renewed.
     */
    internal suspend fun renew(owner: String, t: Tracker, was: TrackerSession): TrackerSession? = renewing.getOrPut(owner to t) { Mutex() }.withLock {
        val before = held(owner, t) ?: return null
        // Somebody else may have signed in meanwhile: what was asked isn't theirs.
        fun TrackerSession.theirs() = takeIf { username == null || was.username == null || username == was.username }
        if (before.access != was.access) return before.theirs()
        val refresh = before.refresh ?: return null
        // Whoever asked may be gone by the time it is through: the old token is spent then, and the new one has to be kept.
        withContext(NonCancellable) {
            val (code, o) = try { askRenewal(t, refresh) ?: return@withContext null } catch (e: Exception) {
                android.util.Log.w("HarborTV", "${t.label} renewal failed: ${e.javaClass.simpleName}")
                return@withContext null
            }
            val refused = if (t == Tracker.Simkl) o.str("error") == "invalid_grant" else code == 400 || code == 401
            val next = if (code == 200) o.session(t, before) else null
            synchronized(this@Trackers) {
                // Signed out, or a newer one arrived, while it was asked for; the role may have moved the connection too.
                val at = (listOf(owner) + signins().keys).firstOrNull { held(it, t)?.access == before.access } ?: return@withContext held(owner, t)?.theirs()
                if (refused) save(at, t, null, quiet = true) else if (next != null) save(at, t, next)
            }
            if (next == null) android.util.Log.w("HarborTV", "${t.label} renewal: HTTP $code")
            next
        }
    }

    private suspend fun askRenewal(t: Tracker, refresh: String): Pair<Int, JsonObject>? = when (t) {
        Tracker.Trakt -> call("POST", "$TRAKT_AUTH/oauth/token", buildJsonObject {
            put("refresh_token", refresh); put("client_id", TRAKT_CLIENT_ID)
            put("redirect_uri", "urn:ietf:wg:oauth:2.0:oob"); put("grant_type", "refresh_token")
        }, emptyMap()).read()
        Tracker.Simkl -> simklOauth("/oauth2/token", "grant_type" to "refresh_token", "refresh_token" to refresh)
        Tracker.Mal -> if (malApp.isEmpty()) null else exchange("POST", MAL_TOKEN, malRefreshForm(malApp, refresh), mapOf("Accept" to "application/json")).read()
        Tracker.AniList -> null
    }

    /** The connection a token answer stands for, with what the `old` one had that it doesn't say again. */
    private fun JsonObject.session(t: Tracker, old: TrackerSession?): TrackerSession? {
        val from = num("created_at")?.takeIf { t == Tracker.Trakt }?.times(1000) ?: System.currentTimeMillis()
        return TrackerSession(str("access_token") ?: return null, str("refresh_token") ?: old?.refresh, from + (num("expires_in") ?: 0) * 1000, old?.username, old?.userId)
    }

    private fun Pair<Int, String>.read(): Pair<Int, JsonObject> = first to (runCatching { Parser.parseToJsonElement(second).jsonObject }.getOrNull() ?: JsonObject(emptyMap()))

    /** A call as the profile's Simkl, renewing its week-long token when due or refused. */
    internal suspend fun simklPost(owner: String, s: TrackerSession, path: String, body: JsonObject): Int {
        suspend fun post(with: TrackerSession) = call("POST", simkl(path), body, simklHeaders(with)).first
        val live = if (s.expiresAt - System.currentTimeMillis() < RENEW_MS) renew(owner, Tracker.Simkl, s) ?: s else s
        val code = post(live)
        if (code != 401) return code
        return renew(owner, Tracker.Simkl, live)?.let { post(it) } ?: code
    }

    /** Simkl's sign-in calls: form-encoded, never with a token. */
    private suspend fun simklOauth(path: String, vararg fields: Pair<String, String>): Pair<Int, JsonObject> {
        val form = FormBody.Builder().add("client_id", SIMKL_CLIENT_ID)
        fields.forEach { (k, v) -> form.add(k, v) }
        return exchange("POST", "$SIMKL_API$path", form.build(), mapOf("User-Agent" to "Harbor/$version")).read()
    }

    private fun traktHeaders(s: TrackerSession) = mapOf(
        "trakt-api-version" to "2", "trakt-api-key" to TRAKT_CLIENT_ID, "Authorization" to "Bearer ${s.access}",
    )

    private fun simklHeaders(s: TrackerSession? = null) = buildMap {
        put("simkl-api-key", SIMKL_CLIENT_ID)
        put("User-Agent", "Harbor/$version")
        s?.let { put("Authorization", "Bearer ${it.access}") }
    }

    private fun simkl(path: String) = "$SIMKL_API$path${if ('?' in path) '&' else '?'}client_id=$SIMKL_CLIENT_ID&app-name=harbor&app-version=$version"

    /** The status and body of a request; a JSON body when `json` is given. */
    private suspend fun call(method: String, url: String, json: JsonObject?, headers: Map<String, String>): Pair<Int, String> =
        exchange(method, url, json?.toString()?.toRequestBody("application/json".toMediaType()), headers)

    private suspend fun exchange(method: String, url: String, body: RequestBody?, headers: Map<String, String>): Pair<Int, String> =
        withContext(Dispatchers.IO) {
            val b = Request.Builder().url(url)
            headers.forEach { (k, v) -> b.header(k, v) }
            send(b.method(method, body).build())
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
        private const val MAL_TOKEN = "https://myanimelist.net/v1/oauth2/token"
        private const val SIMKL_API = "https://api.simkl.com"
        /** Simkl's token lasts 7 days and is renewed in its last one. */
        private const val RENEW_MS = 24L * 3600 * 1000
        /**
         * Refreshed in its last day. A token lasts 7 days, and each refresh spends the refresh
         * token the profile's other devices hold.
         */
        private const val TRAKT_REFRESH_MS = 24L * 3600 * 1000
    }
}

/**
 * One playback's scrobbles (scrobble-hook.ts): start when it plays, pause when it stops, and at
 * the end a stop (watched) from 90% on, or the watched `point` the profile chose, else a pause
 * that other devices can resume from. Clips under 150 s aren't sent.
 */
class Scrobbler(point: Double? = null, private val send: (action: String, progress: Double) -> Unit) {
    private var last: String? = null
    private val watchedAt = point ?: WATCHED_RATIO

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
        if (pos.toDouble() / dur >= watchedAt) { last = "stop"; send("stop", 100.0) }
        else if (last == "start") { last = "pause"; send("pause", p) }
    }

    companion object {
        private const val STUB_MS = 150_000L
        const val WATCHED_RATIO = 0.9
    }
}
