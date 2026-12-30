package app.harbor.core.tracking

import app.harbor.core.streams.content
import app.harbor.core.streams.looseInt
import app.harbor.core.streams.obj
import app.harbor.shared.BuildConfig
import app.harbor.tv.ListPlan
import app.harbor.tv.Net
import app.harbor.tv.Parser
import app.harbor.tv.Tracker
import app.harbor.tv.TrackerSession
import app.harbor.tv.Trackers
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.FormBody
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/** One request sent, and the status and text that came back. Tests stand in their own. */
typealias Send = (Request) -> Pair<Int, String>

val overNetwork: Send = { r -> Net.client.newCall(r).execute().use { it.code to (it.body?.string() ?: "") } }

class Reply(val status: Int, val body: String) {
    val ok: Boolean get() = status in 200..299
    val json: JsonElement? by lazy { runCatching { Parser.parseToJsonElement(body) }.getOrNull() }
}

/** A call that was answered with a refusal. */
class Refused(val status: Int) : Exception("HTTP $status")

/** Nobody answered, or not with what was asked for. */
class Unreachable : Exception("unreachable")

/** A request through `send`, off the caller's thread. A JSON body when `json` is given, else `form`. */
suspend fun Send.call(
    method: String, url: String, json: JsonElement? = null, form: List<Pair<String, String>>? = null, headers: Map<String, String> = emptyMap(),
): Reply = withContext(Dispatchers.IO) {
    val body = when {
        json != null -> json.toString().toRequestBody("application/json".toMediaType())
        form != null -> FormBody.Builder().apply { form.forEach { (k, v) -> add(k, v) } }.build()
        // OkHttp wants a body for these.
        method == "POST" || method == "PATCH" || method == "PUT" -> ByteArray(0).toRequestBody()
        else -> null
    }
    val request = Request.Builder().url(url).method(method, body)
    headers.forEach { (k, v) -> request.header(k, v) }
    this@call(request.build()).let { Reply(it.first, it.second) }
}

/**
 * Calls made as a profile's tracker, the token renewed when due or refused (the Mac's `Trackers.ask`).
 * AniList says a refused token with another number, in a few words; it comes back as 401.
 */
class TrackerCalls(
    val trackers: Trackers,
    private val version: String,
    val send: Send = overNetwork,
    private val now: () -> Long = System::currentTimeMillis,
    private val malApp: String = BuildConfig.MAL_CLIENT_ID,
) {
    fun session(profile: String, t: Tracker): TrackerSession? = trackers.session(profile, t)

    /** What the tracker answers; throws [Refused] where it says no. */
    suspend fun ask(
        profile: String, t: Tracker, method: String, path: String, json: JsonElement? = null, form: List<Pair<String, String>>? = null,
    ): JsonElement? = reply(profile, t, method, path, json, form).let { if (it.ok) it.json else throw Refused(it.status) }

    /** As [ask], with a refusal handed over as it came, for whoever shows the reason in it. */
    suspend fun reply(
        profile: String, t: Tracker, method: String, path: String, json: JsonElement? = null, form: List<Pair<String, String>>? = null,
    ): Reply {
        var s = session(profile, t) ?: throw Refused(401)
        val owner = trackers.serving(profile, t)
        suspend fun with(s: TrackerSession): Reply {
            val headers = mutableMapOf("Accept" to "application/json", "Authorization" to "Bearer ${s.access}")
            val url = when (t) {
                Tracker.Trakt -> TRAKT + path.also { headers += traktHeaders }
                Tracker.Simkl -> {
                    headers["simkl-api-key"] = SIMKL_ID
                    headers["User-Agent"] = "Harbor/$version"
                    "$SIMKL$path${if ('?' in path) '&' else '?'}client_id=$SIMKL_ID&app-name=harbor&app-version=$version"
                }
                Tracker.Mal -> MAL + path
                Tracker.AniList -> ANILIST
            }
            val r = send.call(method, url, json, form, headers)
            return if (t == Tracker.AniList && r.body.length < 4096 && ListPlan.anilistAuthError(r.status, r.body)) Reply(401, r.body) else r
        }
        return try {
            if (due(t, s)) s = renew(owner, t, s) ?: s
            val first = with(s)
            if (first.status == 401) renew(owner, t, s)?.let { with(it) } ?: first else first
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            throw Unreachable()
        }
    }

    /** Trakt's answer to a question that takes no sign-in, asked with the profile's where there is one. */
    suspend fun traktReading(profile: String, path: String): Reply =
        if (session(profile, Tracker.Trakt) != null) reply(profile, Tracker.Trakt, "GET", path)
        else try {
            send.call("GET", TRAKT + path, headers = traktHeaders + ("Accept" to "application/json"))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            throw Unreachable()
        }

    private val traktHeaders get() = mapOf("trakt-api-version" to "2", "trakt-api-key" to TRAKT_ID)

    private fun due(t: Tracker, s: TrackerSession): Boolean =
        s.refresh != null && s.expiresAt - now() < if (t == Tracker.Mal) 5 * 60_000L else 24L * 3600 * 1000

    /** One renewal at a time; one already made by another call or device is used. AniList's can't be renewed. */
    private suspend fun renew(owner: String, t: Tracker, s: TrackerSession): TrackerSession? = if (t == Tracker.AniList) null else renewing.withLock {
        val held = session(owner, t) ?: return null
        if (held.access != s.access) return held.takeIf { it.username == s.username }
        val refresh = held.refresh ?: return null
        val r = try {
            when (t) {
                Tracker.Trakt -> send.call("POST", "https://auth.trakt.tv/oauth/token", json = buildJsonObject {
                    put("refresh_token", refresh); put("client_id", TRAKT_ID)
                    put("redirect_uri", "urn:ietf:wg:oauth:2.0:oob"); put("grant_type", "refresh_token")
                })
                Tracker.Simkl -> send.call(
                    "POST", "$SIMKL/oauth2/token", form = listOf("client_id" to SIMKL_ID, "grant_type" to "refresh_token", "refresh_token" to refresh),
                    headers = mapOf("User-Agent" to "Harbor/$version"),
                )
                else -> send.call(
                    "POST", "https://myanimelist.net/v1/oauth2/token",
                    form = listOf("client_id" to malApp, "grant_type" to "refresh_token", "refresh_token" to refresh),
                )
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            return null
        }
        val o = r.json.obj
        val refused = if (t == Tracker.Simkl) o?.get("error").content == "invalid_grant" else r.status == 400 || r.status == 401
        // Whoever signed out or in while it was asked for is left alone.
        if (session(owner, t)?.access != held.access) return null
        if (refused) { trackers.save(owner, t, null, quiet = true); return null }
        if (!r.ok || o == null) return null
        val access = o["access_token"].content ?: return null
        val lasts = o["expires_in"].looseInt?.toLong() ?: 0
        val from = if (t == Tracker.Trakt) (o["created_at"].looseInt?.toLong()?.times(1000) ?: now()) else now()
        val next = TrackerSession(access, o["refresh_token"].content ?: refresh, from + lasts * 1000, held.username, held.userId)
        trackers.save(owner, t, next)
        next
    }

    /** The picture the person has there; null when there is none, or it couldn't be asked for (TrackerFace.swift). */
    suspend fun face(profile: String, t: Tracker): String? {
        val raw = runCatching {
            when (t) {
                Tracker.Trakt -> ask(profile, t, "GET", "/users/me?extended=full").path("images", "avatar", "full")
                Tracker.Simkl -> ask(profile, t, "POST", "/users/settings", JsonObject(emptyMap())).path("user", "avatar")
                Tracker.Mal -> ask(profile, t, "GET", "/users/@me").path("picture")
                Tracker.AniList -> ask(profile, t, "POST", "", buildJsonObject { put("query", "query { Viewer { avatar { large medium } } }") })
                    .path("data", "Viewer", "avatar").let { it.path("large") ?: it.path("medium") }
            }.content
        }.getOrNull()
        return trackerFace(raw)
    }

    companion object {
        // This fork's own apps, as in Trackers.kt; they have no secret.
        private const val TRAKT_ID = "CQlkYr2ZizfUEaa4MAnW_dGxMbtwG_Vhwbr8UwN66FQ"
        private const val SIMKL_ID = "ab7b56df643be93916033e3d14b8a18ef4a1615fbce7d6fa114382536e46215c"
        const val TRAKT = "https://api.trakt.tv"
        const val SIMKL = "https://api.simkl.com"
        const val MAL = "https://api.myanimelist.net/v2"
        const val ANILIST = "https://graphql.anilist.co"
        private val renewing = Mutex()
    }
}

/** The value under one key after another. */
internal fun JsonElement?.path(vararg keys: String): JsonElement? = keys.fold(this) { at, k -> at.obj?.get(k) }

/** An address to load the picture from; Trakt's may come without its scheme. */
internal fun trackerFace(raw: String?): String? {
    val url = raw?.trim()?.takeIf { it.isNotEmpty() } ?: return null
    return when {
        url.startsWith("//") -> "https:$url"
        url.startsWith("http://") -> "https://" + url.drop(7)
        url.startsWith("https://") -> url
        Regex("[a-z0-9.-]+\\.[a-z]{2,}/.*", RegexOption.IGNORE_CASE).matches(url) -> "https://$url"
        else -> null
    }
}
