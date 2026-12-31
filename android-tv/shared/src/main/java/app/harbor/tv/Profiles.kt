package app.harbor.tv

import android.content.SharedPreferences
import java.security.MessageDigest
import kotlinx.coroutines.async
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/** A Harbor profile as the sync server carries it (the plain, readable `profiles` section). */
data class TvProfile(
    val syncId: String,
    val name: String,
    val avatar: String?,
    val color: String,
    val isPrimary: Boolean,
    /** The profile whose Stremio login this one uses (its syncId), if it shares one. */
    val shareWith: String? = null,
    /** A kid profile: held to the Kids pages (Kids.kt), and the Mac doesn't offer it a Stremio login of its own. */
    val kid: Boolean = false,
    /** A kid profile's daily watching limit, if it has one. */
    val curfewMinutes: Int? = null,
    /** A kid profile's age, which decides how old its films may be meant for. */
    val age: Int? = null,
    /** The places its sidebar leaves out until its PIN is typed (lockable-tabs.ts keys). */
    val lockedTabs: Set<String> = emptySet(),
    /** On the shared settings: a change it makes reaches every other profile on them ([settingsSharers]). */
    val settingsLinked: Boolean = true,
    /** False where only a copy saved by TV 0.11.0 or older tells of the profile: that one didn't keep [settingsLinked]. */
    val settingsKnown: Boolean = true,
) {
    /** Avatars are bundled with the app, the same files the Mac uses. A profile still naming a
     *  removed one shows its initial, as the Mac does. */
    val avatarUri: String? get() = avatar?.takeIf { it.startsWith("/") && !it.startsWith("/avatars/harbor_face_") && it != "/avatars/harbor_misc_02.webp" }?.let { "file:///android_asset$it" }
}

/**
 * The profile that holds the Stremio login `id` uses: itself, or the one its link leads to
 * (shared-login.ts on the Mac). What the login's cloud holds with no record of its own is that
 * profile's, whoever is primary. Links that lead in a circle are settled on the primary.
 */
internal fun loginHolder(profiles: List<TvProfile>, id: String): String {
    val seen = ArrayList<String>()
    var at = id
    while (at !in seen) {
        seen += at
        val next = profiles.firstOrNull { it.syncId == at }?.shareWith ?: return at
        if (next == at || profiles.none { it.syncId == next }) return at
        at = next
    }
    val circle = seen.drop(seen.indexOf(at))
    return circle.firstOrNull { x -> profiles.any { it.syncId == x && it.isPrimary } } ?: circle.min()
}

/** Who takes over the login `id` holds when that profile goes; null when nobody else uses it. */
internal fun loginHeir(profiles: List<TvProfile>, id: String): String? {
    val users = profiles.filter { it.syncId != id && loginHolder(profiles, it.syncId) == id }
    return (users.firstOrNull { it.isPrimary } ?: users.firstOrNull { !it.kid } ?: users.firstOrNull())?.syncId
}

/** The session a renewal answered with. */
internal class Renewed(val token: String, val refresh: String)

/**
 * Asks `send` (the HTTP call: status and body for a request body, throwing an IOException when the
 * server can't be reached) to trade `refresh` for a new session. Null when the server refused it
 * for good; a network failure or a busy server throws a retryable [HarborException], and neither
 * is a refusal. The server may rotate the secret; when it does not send a new one the old stays.
 * If a rotation's reply is lost on the way, the next renewal presents a secret the server has
 * already retired and is refused for good: nothing on this side can tell.
 */
internal suspend fun requestRenewal(refresh: String, send: suspend (body: String) -> Pair<Int, String>): Renewed? {
    val body = buildJsonObject { put("refresh", refresh) }.toString()
    val (code, text) = try {
        send(body)
    } catch (e: java.io.IOException) {
        throw networkFailure()
    }
    if (code !in 200..299) {
        val failure = apiFailure(code, text)
        if (failure.retryable) throw failure
        return null
    }
    val d = runCatching { Parser.parseToJsonElement(text).jsonObject }.getOrNull() ?: throw unexpectedAnswer()
    val t = d["token"]?.jsonPrimitive?.contentOrNull ?: throw unexpectedAnswer()
    return Renewed(t, d["refresh"]?.jsonPrimitive?.contentOrNull ?: refresh)
}

/** How long an access token lasts (ACCESS_MS in service/src/auth.ts). */
internal const val ACCESS_MS = 60 * 60 * 1000L

/** When the service's token ends, by the server's clock: `v1.<claim>.<signature>`, the claim's `e`. Null for anything else. */
internal fun tokenEnds(token: String): Long? = runCatching {
    val (version, claim) = token.split('.')
    if (version != "v1") return@runCatching null
    Parser.parseToJsonElement(String(java.util.Base64.getUrlDecoder().decode(claim))).jsonObject["e"]?.jsonPrimitive?.contentOrNull?.toLongOrNull()
}.getOrNull()

/**
 * Runs `post` without the password, and again with it only for an account made before passwords
 * stayed on the device, which the server can check in no other way.
 */
internal suspend fun <T> withPasswordUpgrade(post: suspend (sendPassword: Boolean) -> T): T = try {
    post(false)
} catch (e: HarborException) {
    if (e.code != "password_upgrade") throw e
    post(true)
}

/** The fork's service: Harbor accounts, the vault's sync sections, and the phone handover. */
internal const val HARBOR_SERVICE = "https://harbor-service.foreverwillin1.workers.dev"
/** The same service's films and shows, kept near whoever asks (service/pages). */
internal const val HARBOR_TITLES = "https://harbor-titles.pages.dev"

/** Harbor's account server: the same sign-in and `profiles` roster the Mac app uses. */
class HarborAccount(
    private val prefs: SharedPreferences,
    private val api: String = HARBOR_SERVICE,
    private val now: () -> Long = System::currentTimeMillis,
) {
    /**
     * The fork's own sync service (service/): the sections upstream's server won't store,
     * the same protocol and the same Harbor sign-in. Mirrors own-backend.ts on the Mac.
     */
    private val ownSync = api
    private val ownSections = setOf(
        "library", "vault", "sealed.library", "sealed.watching", "sealed.watched",
        "vaultkeys", "vaultlink", "devices", "sealed.watchedby",
    )
    private fun isOwn(key: String) = key.substringAfterLast(':') in ownSections
    private val ROSTER = "account:profiles"
    private fun keyOf(d: kotlinx.serialization.json.JsonElement) = d.jsonObject["key"]?.jsonPrimitive?.contentOrNull.orEmpty()
    // Written by sign-in and renewal on IO threads, read by every request.
    @Volatile private var token: String? = prefs.getString("harborToken", null)
    @Volatile private var refresh: String? = prefs.getString("harborRefresh", null)

    val signedIn: Boolean get() = token != null

    /**
     * Harbor refused this session and renewing it failed: what the TV shows is its last copy,
     * and nothing new comes in until someone signs in again. Kept across launches, so the next
     * launch says so before its first pull; a sign-in or sign-out clears it.
     */
    @Volatile var ended: Boolean = prefs.getBoolean("harborEnded", false)
        private set
    /** Told of every change to [ended], from whichever thread saw it. */
    @Volatile var onEndedChange: ((Boolean) -> Unit)? = null

    private fun setEnded(value: Boolean) {
        if (ended == value) return
        ended = value
        prefs.edit().putBoolean("harborEnded", value).apply()
        onEndedChange?.invoke(value)
    }

    val username: String? get() = prefs.getString("harborUser", null)
    /** The account's id: the vault binds everything it seals to it. */
    val accountId: String? get() = prefs.getString("harborUserId", null)

    /**
     * Signs in, up or anew at `path` with what the password proves, `more` beside it. The password itself
     * is sent only for an account made before passwords stayed on the device, once, to move it over.
     */
    private suspend fun prove(path: String, username: String, password: String, more: Map<String, String> = emptyMap()): Pair<JsonObject, ByteArray> {
        val keys = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) { passwordKeys(username, password) }
        val answer = withPasswordUpgrade { sendPassword ->
            val body = buildJsonObject {
                more.forEach { (k, v) -> put(k, v) }
                put("username", username)
                put("authKey", keys.authKey)
                if (sendPassword) put("password", password)
            }.toString()
            val (code, text) = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                val req = Request.Builder().url("$api$path")
                    .header("User-Agent", "Mozilla/5.0 (Linux; Android 9) Harbor")
                    .post(body.toRequestBody("application/json".toMediaType())).build()
                try {
                    Net.client.newCall(req).execute().use { it.code to it.body!!.string() }
                } catch (e: java.io.IOException) {
                    throw networkFailure()
                }
            }
            keepSession(code, text, username)
        }
        return answer to keys.wrapKey
    }

    /** Returns what the password unlocks the vault with; the password itself stays here. */
    suspend fun signIn(username: String, password: String): ByteArray = prove("/identity/api/login", username, password).second

    /** The session a sign-in or sign-up answered with; returns the answer, or throws its failure. */
    private fun keepSession(code: Int, text: String, username: String): JsonObject {
        val d = runCatching { Parser.parseToJsonElement(text).jsonObject }.getOrNull()
        val t = d?.get("token")?.jsonPrimitive?.contentOrNull ?: throw apiFailure(code, text)
        val user = d["user"]?.jsonObject
        adopt(t, d["refresh"]?.jsonPrimitive?.contentOrNull, user?.get("id")?.jsonPrimitive?.contentOrNull, user?.get("username")?.jsonPrimitive?.contentOrNull ?: username)
        return d
    }

    /** Goes by this session from now on: a sign-in's, or one a phone had made for this TV. */
    fun adopt(token: String, refresh: String?, id: String?, username: String) {
        // Reset first: a renewal still on its way for the earlier session must not store over this one.
        renewals.reset()
        answered.clear()
        this.token = token
        this.refresh = refresh
        setEnded(false)
        prefs.edit().putString("harborToken", token).putString("harborRefresh", refresh)
            .putString("harborUser", username).putString("harborUserId", id).putLong(TOKEN_AT, now()).apply()
    }

    // ------------------------------------------------------------ made and changed on the TV (SettingsAccount.kt)

    /** A new account, and what its password locks the vault key with. */
    class Registered(val wrapKey: ByteArray, val recoveryCode: String?)

    /**
     * Makes an account and signs in to it, as identity.ts `registerIdentity` does: the server is
     * sent what the password proves, never the password.
     */
    suspend fun register(username: String, password: String): Registered {
        val (d, wrapKey) = prove("/identity/api/register", username, password)
        return Registered(wrapKey, d["recoveryCode"]?.jsonPrimitive?.contentOrNull)
    }

    /**
     * A new password for an account whose old one is forgotten, proved by the recovery key given at
     * sign-up. Signs in here and out everywhere else; the key is used up and a new one comes back: none
     * where the server took the password and its answer was lost, which the sign-in after it tells.
     */
    suspend fun recover(username: String, recoveryKey: String, password: String): Registered {
        try {
            val (d, wrapKey) = prove("/identity/api/recover", username, password, mapOf("recoveryCode" to recoveryKey))
            unanswered = null
            return Registered(wrapKey, d["recoveryCode"]?.jsonPrimitive?.contentOrNull)
        } catch (e: HarborException) {
            val lost = e.status == 0 || e.status >= 500
            if (!lost && !(e.code == "recovery_invalid" && unanswered == username)) throw e
            if (lost) unanswered = username
            val wrapKey = try { signIn(username, password) } catch (_: HarborException) { throw e }
            unanswered = null
            return Registered(wrapKey, null)
        }
    }

    /** Whose reset was sent and never answered: its recovery key may be used up. */
    @Volatile private var unanswered: String? = null

    /** Sends the account's first `vaultkeys` document; false when the account already has one. */
    suspend fun createVaultKeys(doc: JsonObject): Boolean = push(VAULT_KEYS, 0L, doc) == null

    /**
     * Applies `edit` to the roster (an empty one when the account has none yet) and sends it,
     * again on a conflict, as [setShareWith] does. Null when `edit` refused it (the profile has
     * gone meanwhile); otherwise the roster as sent.
     */
    suspend fun editRoster(edit: (JsonObject) -> JsonObject?): List<TvProfile>? {
        var current: JsonObject? = state().firstOrNull { keyOf(it) == ROSTER }?.jsonObject
        repeat(4) {
            val rev = current?.get("rev")?.jsonPrimitive?.contentOrNull?.toLongOrNull() ?: 0L
            val value = current?.get("value") as? JsonObject ?: JsonObject(emptyMap())
            val doc = edit(value) ?: return null
            current = push(ROSTER, rev, doc) ?: run {
                val roster = parseRoster(doc)
                prefs.edit().putString("roster", encodeRoster(roster)).apply()
                return roster
            }
        }
        throw keptRefusing()
    }

    /**
     * Deletes the account and everything the service keeps for it. The password is asked for again
     * and, as at sign-in, stays here; the caller signs this TV out.
     */
    suspend fun deleteAccount(password: String) {
        val name = username ?: throw unexpectedAnswer()
        val keys = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) { passwordKeys(name, password) }
        withPasswordUpgrade { sendPassword ->
            authed("$api/auth/delete-account", buildJsonObject {
                put("authKey", keys.authKey)
                if (sendPassword) put("password", password)
            }.toString())
        }
    }

    /** A session for a device that is set up from this one. */
    class DeviceSession(val token: String, val refresh: String, val id: String, val username: String)

    /** A session of its own for another device on this account; the one here stays as it is. */
    suspend fun sessionForDevice(): DeviceSession {
        // Renewed on the way, this secret is the one before: the service takes that too.
        val d = Parser.parseToJsonElement(authed("$api/identity/api/session", buildJsonObject { put("refresh", refresh.orEmpty()) }.toString())) as? JsonObject
        val user = d?.get("user") as? JsonObject
        fun JsonObject?.said(k: String) = (this?.get(k) as? JsonPrimitive)?.contentOrNull?.ifEmpty { null } ?: throw unexpectedAnswer()
        return DeviceSession(d.said("token"), d.said("refresh"), user.said("id"), user.said("username"))
    }

    /** Ends a session made for another device, which only its own token can. */
    suspend fun endDeviceSession(session: DeviceSession) = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
        val req = Request.Builder().url("$api/auth/logout").header("Authorization", "Bearer ${session.token}").post("{}".toRequestBody("application/json".toMediaType())).build()
        try { Net.client.newCall(req).execute().close() } catch (_: java.io.IOException) { }
    }

    private val VAULT_KEYS = "account:vaultkeys"
    /** When this device got the token it has, by its own clock. */
    private val TOKEN_AT = "harborTokenAt"

    /** A sign-out has begun that still tells the account's other devices; [signOut] completes it. */
    fun beginSignOut() = prefs.edit().putBoolean(LEAVING, true).apply()

    /** The app was closed before a sign-out was through: it is completed now. */
    fun finishSignOut() { if (prefs.getBoolean(LEAVING, false)) signOut() }

    private val LEAVING = "harborLeaving"

    fun signOut() {
        renewals.reset()
        answered.clear()
        token = null; refresh = null
        setEnded(false)
        prefs.edit().remove(LEAVING).remove("harborToken").remove("harborRefresh").remove(TOKEN_AT).remove("harborUser").remove("harborUserId").remove("roster").apply()
    }

    /**
     * Trades the refresh secret for a new token. False when the server refused it for good (the
     * session is over) or when the session changed meanwhile; a failure to reach the server, or a
     * busy one, throws a retryable [HarborException] and leaves the session as it was.
     */
    private suspend fun renew(started: Long): Boolean {
        val r = refresh ?: return false
        val renewed = requestRenewal(r) { body ->
            kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                val req = Request.Builder().url("$api/identity/api/token/refresh")
                    .post(body.toRequestBody("application/json".toMediaType())).build()
                Net.client.newCall(req).execute().use { it.code to it.body?.string().orEmpty() }
            }
        } ?: return false
        return renewals.commitIf(started) {
            token = renewed.token
            refresh = renewed.refresh
            prefs.edit().putString("harborToken", renewed.token).putString("harborRefresh", renewed.refresh).putLong(TOKEN_AT, now()).apply()
        }
    }

    private val renewals = Renewals(now) { renew(it) }

    /**
     * Whether the token has surely run out. Counted from when this device got it, so a clock that is wrong
     * (common on TVs) says nothing: it can't ask for a renewal before every request. A token kept from an
     * older version has no such time and goes by its own end, once; its renewal gives it one.
     */
    private fun runOut(): Boolean {
        val ends = token?.let(::tokenEnds) ?: return false
        val got = prefs.getLong(TOKEN_AT, 0L)
        return if (got > 0) now() - got >= ACCESS_MS else ends <= now()
    }

    private suspend fun authed(url: String, json: String? = null): String = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
        suspend fun once(): okhttp3.Response {
            val b = Request.Builder().url(url).header("Authorization", "Bearer $token")
            if (json != null) b.post(json.toRequestBody("application/json".toMediaType()))
            return Net.client.newCall(b.build()).execute()
        }
        try {
            var began = renewals.generation
            val session = renewals.epoch
            if (runOut()) {
                renewals.ahead(began)
                began = renewals.generation
            }
            var r = once()
            if (r.code == 401) {
                val renewed = try { renewals.after401(began) } catch (e: Throwable) { r.close(); throw e }
                if (renewed) { r.close(); r = once() }
            }
            // Still refused, and no sign-in or sign-out came meanwhile: this session is over.
            if (r.code == 401 && renewals.epoch == session) setEnded(true)
            else if (r.isSuccessful) setEnded(false)
            r.use {
                val text = it.body?.string().orEmpty()
                if (!it.isSuccessful) throw apiFailure(it.code, text)
                text
            }
        } catch (e: java.io.IOException) {
            throw networkFailure()
        }
    }

    /**
     * Every document on the account: the roster from Harbor, the vault's from the own service.
     * Both or neither: half a state would read as "the account has no vault".
     */
    suspend fun state(): JsonArray = fetchState(api, ownSync, ::isOwn) { base ->
        val account = accountId
        val had = answered[base]?.takeIf { it.account == account }
        var answer = documents(base, had?.changes)
        if (had != null && answer["unchanged"]?.jsonPrimitive?.contentOrNull == "true") {
            if (accountId == account && answer["changes"]?.jsonPrimitive?.longOrNull == had.changes) return@fetchState had.docs
            answer = documents(base, null)
        }
        val docs = answer["docs"] as? JsonArray ?: throw unexpectedAnswer()
        val changes = answer["changes"]?.jsonPrimitive?.longOrNull
        // Someone else may have signed in meanwhile. A service that doesn't count is asked for everything each time.
        if (account != null && accountId == account && changes != null) answered[base] = Answered(account, changes, docs) else answered.remove(base)
        docs
    }

    /** All of an account's documents, and the service's count of its changes they go with. */
    private class Answered(val account: String, val changes: Long, val docs: JsonArray)

    /** The last whole answer of each server, in memory only: the next pull asks whether anything changed since. */
    private val answered = java.util.concurrent.ConcurrentHashMap<String, Answered>()

    private suspend fun documents(base: String, since: Long?): JsonObject {
        val text = authed("$base/sync/v1/state" + if (since != null) "?since=$since" else "")
        return runCatching { Parser.parseToJsonElement(text).jsonObject }.getOrNull() ?: throw unexpectedAnswer()
    }

    /**
     * One write. Null when it was taken; otherwise the server's current document, which the
     * caller merges with and writes again (the server refuses a write on a stale revision).
     */
    suspend fun push(key: String, baseRev: Long, value: kotlinx.serialization.json.JsonElement?): JsonObject? {
        val write = buildJsonObject {
            put("key", key); put("baseRev", baseRev)
            if (value == null) put("clear", true) else put("value", value)
        }
        val body = Parser.parseToJsonElement(authed("${if (isOwn(key)) ownSync else api}/sync/v1/push", buildJsonObject { put("writes", buildJsonArray { add(write) }) }.toString())).jsonObject
        val result = body["results"]?.jsonArray?.firstOrNull()?.jsonObject ?: throw unexpectedAnswer()
        if (result["ok"]?.jsonPrimitive?.contentOrNull == "true") return null
        return result["current"]?.jsonObject ?: throw unexpectedAnswer()
    }

    fun removed(docs: JsonArray): Set<String> = removedProfiles(docs.firstOrNull { keyOf(it) == ROSTER }?.jsonObject?.get("value"))

    /** The household's profiles from a fresh [state]; the last good copy is kept for offline launches. */
    fun roster(docs: JsonArray): List<TvProfile> {
        val doc = docs.firstOrNull { keyOf(it) == ROSTER }
        val list = parseRoster(doc?.jsonObject?.get("value"))
        prefs.edit().putString("roster", encodeRoster(list)).apply()
        return list
    }

    /**
     * Points profile `syncId` at the Stremio login of `shareWith` (a syncId), or its own when null,
     * as the Mac's profile editor does. Only that profile changes, stamped now, so every device
     * adopts it (roster.ts takes the server's copy of each profile). Returns the roster as sent.
     */
    suspend fun setShareWith(syncId: String, shareWith: String?): List<TvProfile> {
        var current: JsonObject = state().firstOrNull { keyOf(it) == ROSTER }?.jsonObject ?: error("The account has no profiles yet")
        repeat(4) {
            val rev = current["rev"]?.jsonPrimitive?.contentOrNull?.toLongOrNull() ?: 0L
            val value = current["value"] as? JsonObject ?: throw unexpectedAnswer()
            val doc = withShare(value, syncId, shareWith, System.currentTimeMillis()) ?: error("This profile is no longer on the account")
            current = push(ROSTER, rev, doc) ?: run {
                val roster = parseRoster(doc)
                prefs.edit().putString("roster", encodeRoster(roster)).apply()
                return roster
            }
        }
        throw keptRefusing()
    }

    fun cachedRoster(): List<TvProfile> = runCatching { parseRoster(Parser.parseToJsonElement(prefs.getString("roster", "")!!), saved = true) }.getOrDefault(emptyList())
}

/**
 * The profiles a change made in `id`'s Settings is for: itself first, and with it every other one
 * on the shared settings, unless it has its own. One of which that isn't known yet is left out, and
 * hears of the change later ([ChangesToShare]).
 */
internal fun settingsSharers(profiles: List<TvProfile>, id: String): List<String> {
    fun shares(p: TvProfile) = p.settingsLinked && p.settingsKnown
    if (profiles.none { it.syncId == id && shares(it) }) return listOf(id)
    return listOf(id) + profiles.filter { shares(it) && it.syncId != id }.map { it.syncId }
}

/**
 * Every document on the account from `fetch` (a base URL's `/sync/v1/state` docs): the roster
 * from `api`, the sections `isOwn` names from `ownSync`. One request when both are one server.
 */
internal suspend fun fetchState(api: String, ownSync: String, isOwn: (String) -> Boolean, fetch: suspend (String) -> JsonArray): JsonArray {
    fun keyName(d: kotlinx.serialization.json.JsonElement) = d.jsonObject["key"]?.jsonPrimitive?.contentOrNull.orEmpty()
    if (api.trimEnd('/') == ownSync.trimEnd('/')) return fetch(api)
    return kotlinx.coroutines.coroutineScope {
        val harbor = async { fetch(api) }
        val own = async { fetch(ownSync) }
        JsonArray(harbor.await().filter { !isOwn(keyName(it)) } + own.await().filter { isOwn(keyName(it)) })
    }
}

/** The household's profiles from a `profiles` document, or from the copy `saved` of one. */
internal fun parseRoster(v: kotlinx.serialization.json.JsonElement?, saved: Boolean = false): List<TvProfile> {
    val arr: JsonArray = when (v) {
        is JsonObject -> v["profiles"]?.jsonArray
        is JsonArray -> v
        else -> null
    } ?: return emptyList()
    return arr.mapNotNull {
        val o = it.jsonObject
        if (o["deletedAt"]?.jsonPrimitive?.contentOrNull?.let { d -> d != "null" } == true) return@mapNotNull null
        val kid = o["kid"] as? JsonObject
        TvProfile(
            syncId = o["syncId"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null,
            name = o["name"]?.jsonPrimitive?.contentOrNull ?: "Profile",
            avatar = o["avatar"]?.jsonPrimitive?.contentOrNull?.takeIf { a -> a != "null" },
            color = o["color"]?.jsonPrimitive?.contentOrNull ?: "#888888",
            isPrimary = o["isPrimary"]?.jsonPrimitive?.contentOrNull == "true",
            shareWith = o["shareStremioWith"]?.jsonPrimitive?.contentOrNull?.takeIf { s -> s != "null" && s.isNotBlank() },
            kid = kid != null,
            curfewMinutes = kid?.get("curfewMinutes")?.jsonPrimitive?.contentOrNull?.toIntOrNull(),
            age = (kid?.get("age") as? JsonPrimitive)?.contentOrNull?.toIntOrNull(),
            lockedTabs = (o["lockedTabs"] as? JsonObject)?.filterValues { v -> (v as? JsonPrimitive)?.contentOrNull == "true" }?.keys?.toSet().orEmpty(),
            settingsLinked = (o["settingsLinked"] as? JsonPrimitive)?.contentOrNull != "false",
            settingsKnown = !saved || "settingsLinked" in o,
        )
    }
}

/** The profiles removed from the account, on any device: a removed one stays on the document, marked. */
internal fun removedProfiles(v: kotlinx.serialization.json.JsonElement?): Set<String> =
    ((v as? JsonObject)?.get("profiles") as? JsonArray).orEmpty().mapNotNull { e ->
        val o = e as? JsonObject ?: return@mapNotNull null
        val at = (o["deletedAt"] as? JsonPrimitive)?.contentOrNull
        (o["syncId"] as? JsonPrimitive)?.contentOrNull?.takeIf { at != null }
    }.toSet()

/** Whether a preference is kept for one of `profiles`: its id is a part of the key ("curfew.<id>", "speed.<id>.<show>"). */
fun keptFor(key: String, profiles: Set<String>): Boolean = key.split('.', '/').any { it in profiles }

internal fun encodeRoster(list: List<TvProfile>): String = buildJsonArray {
    list.forEach { p ->
        add(buildJsonObject {
            put("syncId", p.syncId); put("name", p.name); p.avatar?.let { put("avatar", it) }; put("color", p.color); put("isPrimary", p.isPrimary)
            p.shareWith?.let { put("shareStremioWith", it) }
            if (p.kid) put("kid", buildJsonObject { p.curfewMinutes?.let { put("curfewMinutes", it) }; p.age?.let { put("age", it) } })
            if (p.settingsKnown) put("settingsLinked", p.settingsLinked)
            if (p.lockedTabs.isNotEmpty()) put("lockedTabs", buildJsonObject { p.lockedTabs.forEach { put(it, true) } })
        })
    }
}.toString()

/**
 * The roster `value` with profile `syncId` linked to `shareWith`'s Stremio login (null: its own)
 * and stamped `now`; every other field and profile as it was. Null when the profile isn't there.
 */
internal fun withShare(value: JsonObject, syncId: String, shareWith: String?, now: Long): JsonObject? {
    val list = value["profiles"] as? JsonArray ?: return null
    fun idOf(e: kotlinx.serialization.json.JsonElement) = (e as? JsonObject)?.get("syncId")?.jsonPrimitive?.contentOrNull
    if (list.none { idOf(it) == syncId }) return null
    val next = JsonArray(list.map { e ->
        if (idOf(e) != syncId) e
        else JsonObject(e.jsonObject + mapOf("shareStremioWith" to (shareWith?.let(::JsonPrimitive) ?: JsonNull), "updatedAt" to JsonPrimitive(now)))
    })
    return JsonObject(value + ("profiles" to next))
}
