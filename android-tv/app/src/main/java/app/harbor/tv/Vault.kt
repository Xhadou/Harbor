package app.harbor.tv

import android.content.SharedPreferences
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

enum class VaultStatus {
    /** Nobody on the account has set the vault up. */
    Off,
    /** The account has a key and this TV does not (or holds an older one). */
    Locked,
    Ready,
}

/** A profile's own watched marks (manual-watched.ts keys "id|season|episode"; film ids). */
data class WatchedMarks(val episodes: Set<String>, val unwatched: Set<String>, val movies: Set<String>)

/** A title's library record for one profile (profile-library.ts): the later record decides. */
data class OwnerRecord(val on: Boolean, val t: Long)

/**
 * The account vault on this TV, read-only: the key (from a device that has it, or the
 * recovery key) and what the Mac sealed with it per profile — its Stremio sign-in, which
 * titles it put in a shared library, its private Continue Watching.
 *
 * The documents are kept as the server sent them, still sealed, and opened when read. The
 * key itself sits in the app's private preferences next to the Harbor and Stremio tokens:
 * on a TV those are what an attacker with the app's data would already have.
 */
class Vault(private val prefs: SharedPreferences, private val harbor: HarborAccount) {
    private var docs: Map<String, JsonElement> = loadDocs()

    private fun loadDocs(): Map<String, JsonElement> = runCatching {
        Parser.parseToJsonElement(prefs.getString(DOCS, "{}")!!).jsonObject.toMap()
    }.getOrDefault(emptyMap())

    /** Keeps the documents the vault needs from a fresh pull; everything else is ignored. */
    fun ingest(state: JsonArray) {
        val kept = state.mapNotNull { d ->
            val o = d.jsonObject
            val key = o["key"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
            val value = o["value"] ?: return@mapNotNull null
            if (key == KEYS || SECTIONS.any { key.endsWith(":$it") }) key to value else null
        }.toMap()
        docs = kept
        prefs.edit().putString(DOCS, JsonObject(kept).toString()).apply()
    }

    private fun keyName(account: String) = "vaultKey.$account"

    private fun storedKey(): ByteArray? {
        val account = harbor.accountId ?: return null
        return prefs.getString(keyName(account), null)?.let { runCatching { VaultCrypto.fromBase64(it) }.getOrNull() }?.takeIf { it.size == 32 }
    }

    private fun accountKid(): String? = docs[KEYS]?.let { (it as? JsonObject)?.get("kid")?.jsonPrimitive?.contentOrNull }

    fun status(): VaultStatus {
        val kid = accountKid()
        val raw = storedKey()
        return when {
            kid == null -> if (raw != null) VaultStatus.Ready else VaultStatus.Off
            raw == null -> VaultStatus.Locked
            VaultCrypto.keyIdOf(raw) == kid -> VaultStatus.Ready
            else -> VaultStatus.Locked
        }
    }

    private fun usableKey(): ByteArray? = if (status() == VaultStatus.Ready) storedKey() else null

    private fun store(raw: ByteArray) {
        val account = harbor.accountId ?: return
        prefs.edit().putString(keyName(account), VaultCrypto.toBase64(raw)).apply()
    }

    /** A Harbor sign-out forgets the key and the documents, as the Mac does. */
    fun forget() {
        val e = prefs.edit().remove(DOCS)
        prefs.all.keys.filter { it.startsWith("vaultKey.") }.forEach { e.remove(it) }
        e.apply()
        docs = emptyMap()
        pending = null
    }

    // ------------------------------------------------------------ opening

    /** The plain contents of a profile's sealed section, or null when absent or not openable here. */
    private fun open(syncId: String, section: String): JsonElement? {
        val raw = usableKey() ?: return null
        val account = harbor.accountId ?: return null
        val sealed = docs["$syncId:$section"] as? JsonObject ?: return null
        // The profile vault keeps the binding the first vault build used; the sections add their name.
        val context = if (section == "vault") "$account|$syncId" else "$account|$syncId|$section"
        return openSealed(raw, context, sealed)
    }

    /** What a sealed document of this account holds, for `context`; null when this key can't open it. */
    private fun openSealed(raw: ByteArray, context: String, sealed: JsonObject): JsonElement? {
        fun f(k: String) = sealed[k]?.jsonPrimitive?.contentOrNull
        val text = VaultCrypto.openVault(raw, context, f("kid") ?: return null, f("iv") ?: return null, f("ct") ?: return null) ?: return null
        val value = runCatching { Parser.parseToJsonElement(text) }.getOrNull() ?: return null
        val z = (value as? JsonObject)?.takeIf { it.size == 1 }?.get("z")?.jsonPrimitive?.contentOrNull ?: return value
        return runCatching { Parser.parseToJsonElement(VaultCrypto.gunzip(VaultCrypto.fromBase64(z))) }.getOrNull()
    }

    /**
     * Puts one playback into the profile's own Continue Watching and resume point, the stores
     * its Mac keeps for a profile that shares a Stremio login, and sends the document back.
     * Same shape as private-sections.ts: per store `{ items: { key: { t, v } }, gone }`, which
     * the Mac merges key by key (keyed-merge.ts), so its entries are never replaced whole.
     * A finished film leaves Continue Watching as a removal, as it does on the Mac.
     * False when this TV can't seal for the account (vault locked); a failure to send throws a [HarborException].
     */
    suspend fun recordWatching(syncId: String, cw: JsonObject, resumeKey: String, resume: JsonObject, finishedMovie: Boolean): Boolean {
        val id = cw["id"]?.jsonPrimitive?.contentOrNull ?: return false
        val t = cw["t"]?.jsonPrimitive?.longOrNull ?: System.currentTimeMillis()
        return editSealed(syncId, "sealed.watching") { next ->
            next["cw"] = withEntry(next["cw"], id, t, if (finishedMovie) null else cw)
            next["resume"] = withEntry(next["resume"], resumeKey, t, if (finishedMovie) null else resume)
        }
    }

    /**
     * Ticks a finished episode (`season`/`episode`) or film as watched in the profile's own
     * marks (manual-watched.ts, movie-watched.ts), the ones its Mac keeps for a profile that
     * shares a Stremio login, and takes back an earlier "unwatched" for it.
     */
    suspend fun recordWatched(syncId: String, id: String, season: Int?, episode: Int?): Boolean {
        val t = System.currentTimeMillis()
        return editSealed(syncId, "sealed.watched") { next ->
            if (season != null && episode != null) {
                val key = "$id|$season|$episode"
                next["episodes"] = withEntry(next["episodes"], key, t, JsonObject(emptyMap()), set = true)
                next["unwatched"] = withEntry(next["unwatched"], key, t, null)
                next["unwatchedAt"] = withEntry(next["unwatchedAt"], key, t, null)
            } else {
                next["movies"] = withEntry(next["movies"], id, t, JsonObject(emptyMap()), set = true)
            }
        }
    }

    /**
     * Takes a watched mark back (manual-watched.ts `markUnwatched`, movie-watched.ts): an
     * episode leaves the watched set and joins the unwatched one, with its time, which wins
     * over Stremio's own tick; a film leaves both of its sets.
     */
    suspend fun recordUnwatched(syncId: String, id: String, season: Int?, episode: Int?): Boolean {
        val t = System.currentTimeMillis()
        return editSealed(syncId, "sealed.watched") { next ->
            if (season != null && episode != null) {
                val key = "$id|$season|$episode"
                next["episodes"] = withEntry(next["episodes"], key, t, null)
                next["watchedAt"] = withEntry(next["watchedAt"], key, t, null)
                next["unwatched"] = withEntry(next["unwatched"], key, t, JsonObject(emptyMap()), set = true)
                next["unwatchedAt"] = withEntry(next["unwatchedAt"], key, t, JsonPrimitive(t))
            } else {
                next["movies"] = withEntry(next["movies"], id, t, null)
                next["flags"] = withEntry(next["flags"], id, t, null)
            }
        }
    }

    /**
     * Takes titles off the profile's own Continue Watching (cw-dismiss.ts): a dismissal at
     * `t` hides every entry not newer than it, so watching again brings the title back.
     */
    suspend fun recordDismissed(syncId: String, ids: Collection<String>, videoId: String?): Boolean {
        val t = System.currentTimeMillis()
        return editSealed(syncId, "sealed.watching") { next ->
            var store = next["dismissed"]
            for (id in ids) store = withEntry(store, id, t, buildJsonObject { put("t", t); videoId?.let { put("v", it) } })
            next["dismissed"] = store ?: JsonObject(emptyMap())
        }
    }

    /**
     * Puts titles in or out of the profile's share of a library it shares with others
     * (profile-library.ts `recordLibraryOwnership`): one `{ on, t }` per id in the sealed
     * library's owners map.
     */
    suspend fun recordOwnership(syncId: String, ids: Collection<String>, on: Boolean, t: Long = System.currentTimeMillis()): Boolean =
        editSealed(syncId, "sealed.library") { next ->
            var owners = next["owners"]
            for (id in ids) owners = withEntry(owners, id, t, buildJsonObject { put("on", on); put("t", t) })
            next["owners"] = owners ?: JsonObject(emptyMap())
        }

    /**
     * Opens the profile's sealed section, lets `change` edit it, seals and sends it back,
     * again on a conflict. False when this TV can't seal for the account (vault locked); a
     * failure to send (no connection, the server refusing, the section not fitting) is thrown
     * as a [HarborException] so the caller knows the change is not in the cloud.
     */
    private suspend fun editSealed(syncId: String, section: String, change: (MutableMap<String, JsonElement>) -> Unit): Boolean =
        editSealedIf(syncId, section) { change(it); true }

    /** As editSealed; `change` returning false means nothing to send. */
    private suspend fun editSealedIf(syncId: String, section: String, change: (MutableMap<String, JsonElement>) -> Boolean): Boolean {
        val raw = usableKey() ?: return false
        val account = harbor.accountId ?: return false
        val key = "$syncId:$section"
        // The profile vault keeps the first vault build's binding and isn't packed (vault-section.ts).
        val whole = section == "vault"
        val context = if (whole) "$account|$syncId" else "$account|$syncId|$section"
        fun seal(payload: JsonObject): JsonObject {
            val plain = payload.toString()
            val packed = if (whole) plain else buildJsonObject { put("z", VaultCrypto.toBase64(VaultCrypto.gzip(plain))) }.toString()
            return JsonObject(VaultCrypto.sealVault(raw, context, packed).mapValues { (_, v) -> if (v is Int) JsonPrimitive(v) else JsonPrimitive(v.toString()) })
        }
        fun bytes(doc: JsonObject) = doc.toString().toByteArray().size
        var current: JsonObject? = harbor.state().firstOrNull { it.jsonObject["key"]?.jsonPrimitive?.contentOrNull == key }?.jsonObject
        repeat(4) {
            val rev = current?.get("rev")?.jsonPrimitive?.longOrNull ?: 0L
            val sealed = current?.get("value") as? JsonObject
            // A document this key can't open is someone's data: never write over it.
            val payload = if (sealed == null) JsonObject(emptyMap()) else openSealed(raw, context, sealed) as? JsonObject ?: return false
            val next = payload.toMutableMap()
            if (!change(next)) return true
            val budget = SyncLimits.budget(key)
            var doc = seal(JsonObject(next))
            if (bytes(doc) > budget) {
                // The oldest history goes first; what is refused outright is not sent in vain.
                val fit = trimToBudget(JsonObject(next), budget) { bytes(seal(it)) } ?: throw tooLarge()
                android.util.Log.w("HarborTV", "$key over its size limit: ${fit.dropped} oldest entries left out")
                doc = seal(fit.payload)
            }
            current = harbor.push(key, rev, doc) ?: run {
                docs = docs + (key to doc)
                prefs.edit().putString(DOCS, JsonObject(docs).toString()).apply()
                return true
            }
        }
        throw keptRefusing()
    }

    /**
     * One keyed store with `key` written at `t`, or removed at `t` when `value` is null. A set's
     * entries carry only their time (keyed-merge.ts trackStore).
     */
    private fun withEntry(store: JsonElement?, key: String, t: Long, value: JsonElement?, set: Boolean = false): JsonObject {
        val o = store as? JsonObject
        val items = ((o?.get("items") as? JsonObject) ?: JsonObject(emptyMap())).toMutableMap()
        val gone = ((o?.get("gone") as? JsonObject) ?: JsonObject(emptyMap())).toMutableMap()
        if (value == null) {
            items.remove(key)
            gone[key] = JsonPrimitive(t)
        } else {
            items[key] = buildJsonObject { put("t", t); if (!set) put("v", value) }
            gone.remove(key)
        }
        return buildJsonObject { put("items", JsonObject(items)); put("gone", JsonObject(gone)) }
    }

    /** The profile's own sign-ins to other services, as its vault carries them (account-signins.ts). */
    fun signins(syncId: String): Map<String, SigninEntry> =
        parseSignins((open(syncId, "vault") as? JsonObject)?.get("signins"))

    /** Which sign-ins and keys the profile takes from the primary instead, with when each was chosen. */
    fun sources(syncId: String): Map<String, SigninEntry> =
        parseSignins((open(syncId, "vault") as? JsonObject)?.get("sources"))

    /**
     * Puts each sign-in and choice of `mine` that changed later than the vault's copy into the
     * profile's vault, leaving its Stremio sign-in, settings and the rest as they are.
     */
    suspend fun writeSignins(syncId: String, mine: Map<String, SigninEntry>, choices: Map<String, SigninEntry>): Boolean =
        editSealedIf(syncId, "vault") { next ->
            fun merge(field: String, ours: Map<String, SigninEntry>): Boolean {
                val current = next[field] as? JsonObject
                val theirs = parseSignins(current)
                val newer = ours.filter { (k, e) -> e.t > (theirs[k]?.t ?: -1) }
                if (newer.isEmpty()) return false
                next[field] = JsonObject((current ?: JsonObject(emptyMap())) + newer.mapValues { (_, e) -> buildJsonObject { put("t", e.t); put("v", e.v) } })
                return true
            }
            val a = merge("signins", mine)
            val b = merge("sources", choices)
            a || b
        }

    private fun parseSignins(e: JsonElement?): Map<String, SigninEntry> =
        (e as? JsonObject)?.mapNotNull { (k, v) ->
            val o = v as? JsonObject ?: return@mapNotNull null
            val t = num(o["t"]) ?: return@mapNotNull null
            k to SigninEntry(t, (o["v"] as? JsonPrimitive)?.takeIf { it.isString }?.content)
        }?.toMap().orEmpty()

    /** Seals a Stremio sign-in made on this TV into the profile's vault, where its Mac takes it up too (vault-section.ts). */
    suspend fun writeStremio(syncId: String, authKey: String, user: JsonObject): Boolean =
        editSealed(syncId, "vault") { it["stremio"] = buildJsonObject { put("authKey", authKey); put("user", user) } }

    /** The profile's own Stremio sign-in, as its Mac sealed it. */
    fun stremioKey(syncId: String): String? =
        (open(syncId, "vault") as? JsonObject)?.get("stremio")?.let { it as? JsonObject }
            ?.get("authKey")?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }

    /** The hash of the PIN a grown-up set on the Mac to hold a kid profile, if any. */
    fun parentPin(syncId: String): String? = parentPinOf(open(syncId, "vault"))

    /** The profile's plain settings as its Mac syncs them (the `settings` section): never the machine's own. */
    fun settings(syncId: String): JsonObject? = docs["$syncId:settings"] as? JsonObject

    /** A sealed setting of the profile, such as the TMDB key its Mac holds (vault-section.ts). */
    fun sealedSetting(syncId: String, field: String): String? =
        ((open(syncId, "vault") as? JsonObject)?.get("settings") as? JsonObject)?.get(field)
            ?.let { it as? JsonPrimitive }?.contentOrNull?.takeIf { it.isNotBlank() }

    private fun items(payload: JsonElement?, store: String): Map<String, JsonObject> =
        ((payload as? JsonObject)?.get(store) as? JsonObject)?.get("items")?.let { it as? JsonObject }
            ?.mapNotNull { (k, v) -> (v as? JsonObject)?.let { k to it } }?.toMap().orEmpty()

    /** Which titles the profile put in (or took out of) the library it shares. */
    fun owners(syncId: String): Map<String, OwnerRecord> =
        items(open(syncId, "sealed.library"), "owners").mapNotNull { (id, e) ->
            val v = e["v"] as? JsonObject ?: return@mapNotNull null
            val on = v["on"]?.jsonPrimitive?.contentOrNull?.toBooleanStrictOrNull() ?: return@mapNotNull null
            id to OwnerRecord(on, v["t"]?.jsonPrimitive?.longOrNull ?: e["t"]?.jsonPrimitive?.longOrNull ?: 0L)
        }.toMap()

    /** The profile's own watched marks, as raw keys per store; empty for the primary, whose marks are Stremio's. */
    fun watchedMarks(syncId: String): WatchedMarks {
        val payload = open(syncId, "sealed.watched")
        return WatchedMarks(
            episodes = items(payload, "episodes").keys,
            unwatched = items(payload, "unwatched").keys,
            movies = items(payload, "movies").keys + items(payload, "flags").keys,
        )
    }

    /** The profile's own Continue Watching (local-cw.ts entries), newest first, without finished or dismissed ones. */
    fun privateContinue(syncId: String): List<LibItem> {
        val payload = open(syncId, "sealed.watching")
        val dismissed = items(payload, "dismissed").mapValues { (_, e) -> num(e["t"]) ?: 0L }
        // A film marked watched hides its saved place unless it was played again after the mark.
        val marks = open(syncId, "sealed.watched")
        val filmMarks = (items(marks, "movies") + items(marks, "flags")).mapValues { (_, e) -> num(e["t"]) ?: 0L }
        return items(payload, "cw").mapNotNull { (key, e) ->
            val v = e["v"] as? JsonObject ?: return@mapNotNull null
            val id = v["id"]?.jsonPrimitive?.contentOrNull ?: key
            val t = num(v["t"]) ?: num(e["t"]) ?: 0L
            if ((dismissed[key] ?: dismissed[id] ?: -1L) >= t) return@mapNotNull null
            val pos = num(v["positionMs"]) ?: 0L
            val dur = num(v["durationMs"]) ?: 0L
            if (pos <= 0) return@mapNotNull null
            val type = v["type"]?.jsonPrimitive?.contentOrNull ?: "movie"
            // Films follow the film rule (done at 90%, or marked watched); an episode keeps its card until 92%.
            if (type == "movie") {
                if (movieDoneWith(pos, dur, (filmMarks[id] ?: filmMarks[key] ?: -1L) >= t)) return@mapNotNull null
            } else if (dur > 0 && pos.toDouble() / dur >= 0.92) return@mapNotNull null
            t to LibItem(
                _id = id,
                name = v["name"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                type = type,
                poster = v["poster"]?.jsonPrimitive?.contentOrNull,
                _mtime = isoOf(t),
                state = LibState(timeOffset = pos, duration = dur, video_id = v["videoId"]?.jsonPrimitive?.contentOrNull ?: id),
            )
        }.sortedByDescending { it.first }.map { it.second }.distinctBy { it._id }
    }

    private fun num(e: JsonElement?): Long? = (e as? JsonPrimitive)?.let { it.longOrNull ?: it.doubleOrNull?.toLong() }

    // ------------------------------------------------------------ recovery key

    /** False when the code is not the account's recovery key. */
    fun unlockWithRecovery(input: String): Boolean {
        val account = harbor.accountId ?: return false
        val code = VaultCrypto.normalizeCode(input, VaultCrypto.RECOVERY_CODE_LENGTH) ?: return false
        val wrap = (docs[KEYS] as? JsonObject)?.get("recovery") as? JsonObject ?: return false
        fun f(k: String) = wrap[k]?.jsonPrimitive?.contentOrNull
        val raw = VaultCrypto.unwrapWithRecovery(f("kid") ?: return false, f("salt") ?: return false, f("iv") ?: return false, f("ct") ?: return false, code, account)
            ?: return false
        store(raw)
        return true
    }

    // ------------------------------------------------------------ linking

    private var pending: VaultCrypto.PendingLink? = null

    /** Asks the account's other devices for the key. Returns the code to show. */
    suspend fun requestLink(name: String): String {
        val created = withContext(Dispatchers.Default) { VaultCrypto.createLinkRequest(name.take(60)) }
        val r = created.request
        editLink { requests, _ ->
            requests[r.id] = buildJsonObject { put("id", r.id); put("pub", r.pub); put("name", r.name); put("at", r.at); put("mac", r.mac) }
        }
        pending = created
        return created.code
    }

    /** True once a device answered with the account's key; it is kept and the request withdrawn. */
    suspend fun checkLink(): Boolean {
        val p = pending ?: return false
        val state = harbor.state()
        ingest(state)
        val doc = state.firstOrNull { it.jsonObject["key"]?.jsonPrimitive?.contentOrNull == LINK }?.jsonObject?.get("value") as? JsonObject
        val res = (doc?.get("responses") as? JsonObject)?.get(p.request.id) as? JsonObject ?: return false
        fun f(k: String) = res[k]?.jsonPrimitive?.contentOrNull
        val raw = withContext(Dispatchers.Default) {
            VaultCrypto.openLinkResponse(p, f("id") ?: "", f("pub") ?: "", f("iv") ?: "", f("ct") ?: "", res["at"]?.jsonPrimitive?.longOrNull ?: 0L, f("mac") ?: "")
        } ?: return false
        val kid = accountKid()
        if (kid != null && VaultCrypto.keyIdOf(raw) != kid) return false
        store(raw)
        runCatching { cancelLink() }
        return true
    }

    suspend fun cancelLink() {
        val p = pending ?: return
        pending = null
        editLink { requests, responses -> requests.remove(p.request.id); responses.remove(p.request.id) }
    }

    /**
     * Read, change and write the account's link document, again on a conflict. Entries older
     * than the link lifetime drop out, as on the Mac.
     */
    private suspend fun editLink(change: (MutableMap<String, JsonElement>, MutableMap<String, JsonElement>) -> Unit) {
        var current: JsonObject? = harbor.state().firstOrNull { it.jsonObject["key"]?.jsonPrimitive?.contentOrNull == LINK }?.jsonObject
        repeat(4) {
            val rev = current?.get("rev")?.jsonPrimitive?.longOrNull ?: 0L
            val value = current?.get("value") as? JsonObject
            val now = System.currentTimeMillis()
            fun fresh(k: String) = ((value?.get(k) as? JsonObject) ?: JsonObject(emptyMap())).filterValues {
                val at = (it as? JsonObject)?.get("at")?.jsonPrimitive?.longOrNull ?: return@filterValues false
                now - at < LINK_TTL_MS
            }.toMutableMap()
            val requests = fresh("requests")
            val responses = fresh("responses")
            change(requests, responses)
            val next = if (requests.isEmpty() && responses.isEmpty()) null
            else buildJsonObject { put("requests", JsonObject(requests)); put("responses", JsonObject(responses)) }
            current = harbor.push(LINK, rev, next) ?: return
        }
        throw keptRefusing()
    }

    companion object {
        private const val DOCS = "vaultDocs"
        private const val KEYS = "account:vaultkeys"
        private const val LINK = "account:vaultlink"
        private const val LINK_TTL_MS = 15 * 60_000L
        private val SECTIONS = listOf("vault", "sealed.library", "sealed.watching", "sealed.watched", "settings")
        /** How long a shown code stays good; a new one is asked for a little before. */
        const val CODE_LIFETIME_MS = LINK_TTL_MS - 60_000L
    }
}
