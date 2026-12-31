package app.harbor.tv

import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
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
 * The documents are kept as the server sent them, still sealed. What is read of them stays open
 * in memory while its profile is on ([closeOpened]) and is never written down. The key itself
 * sits in the app's private preferences next to the Harbor and Stremio tokens: on a TV those are
 * what an attacker with the app's data would already have.
 */
class Vault(
    private val prefs: SharedPreferences,
    internal val harbor: HarborAccount,
    internal val sync: SyncDocs = HarborSyncDocs(harbor),
    internal val now: () -> Long = System::currentTimeMillis,
) {
    @Volatile private var docs: Map<String, JsonElement> = loadDocs()

    /** What a document held at a revision. One object, so that no thread ever meets the one without the other. */
    private class Known(val value: JsonElement, val rev: Long)

    /**
     * Each document as the account last said it is, or took it from here: a change starts from there and is sent
     * at once. In memory only, so that a revision never outlives a run.
     */
    @Volatile private var known: Map<String, Known> = emptyMap()

    private fun loadDocs(): Map<String, JsonElement> = runCatching {
        Parser.parseToJsonElement(prefs.getString(DOCS, "{}")!!).jsonObject.toMap()
    }.getOrDefault(emptyMap())

    /** Keeps the documents the vault needs from a fresh pull; everything else is ignored. False when they are the ones it has. */
    fun ingest(state: JsonArray): Boolean {
        val pulled = state.mapNotNull { d ->
            val o = d.jsonObject
            val key = o["key"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
            val value = o["value"] ?: return@mapNotNull null
            if (key == KEYS || SECTIONS.any { key.endsWith(":$it") }) key to Known(value, o["rev"]?.jsonPrimitive?.longOrNull ?: 0L) else null
        }.toMap()
        val kept = pulled.mapValues { it.value.value }
        val changed = synchronized(this) {
            val had = docs
            val changed = had != kept
            if (changed) {
                // What stayed the same is the same document still, so what was opened of it holds.
                docs = kept.mapValues { (key, value) -> had[key]?.takeIf { it == value } ?: value }
                prefs.edit().putString(DOCS, JsonObject(kept).toString()).apply()
            }
            known = pulled.filterValues { it.rev > 0 }.mapValues { (key, k) -> Known(docs.getValue(key), k.rev) }
            changed
        }
        unlockWithPassword()
        takeOffered()
        return changed
    }

    private fun keyName(account: String) = "vaultKey.$account"

    private fun passwordKeyName(account: String) = "passwordKey.$account"

    /** From sign-in: what the password unlocks the vault key with, used after the next pull. */
    fun rememberPasswordKey(wrapKey: ByteArray) {
        val account = harbor.accountId ?: return
        prefs.edit().putString(passwordKeyName(account), VaultCrypto.toBase64(wrapKey)).apply()
    }

    /** What the password unlocks the vault key with, where a sign-in left it here. */
    internal fun passwordKey(account: String): ByteArray? =
        prefs.getString(passwordKeyName(account), null)?.let { runCatching { VaultCrypto.fromBase64(it) }.getOrNull() }

    private fun unlockWithPassword() {
        if (status() != VaultStatus.Locked) return
        openedWithPassword(harbor.accountId ?: return)?.let(::store)
    }

    private fun offeredKeyName(account: String) = "offeredKey.$account"

    /**
     * From a phone that signed this TV in: the vault key it holds. Which one is the account's is known
     * after the next pull, so it waits for that, also over a restart, and only then counts.
     */
    fun offerKey(raw: ByteArray) {
        val account = harbor.accountId ?: return
        prefs.edit().putString(offeredKeyName(account), VaultCrypto.toBase64(raw)).apply()
    }

    private fun takeOffered() {
        val account = harbor.accountId ?: return
        val raw = prefs.getString(offeredKeyName(account), null)?.let { runCatching { VaultCrypto.fromBase64(it) }.getOrNull() } ?: return
        if (raw.size == 32 && VaultCrypto.keyIdOf(raw) == accountKid()) store(raw)
        prefs.edit().remove(offeredKeyName(account)).apply()
    }

    /** The account's key, opened with the password's; null when it isn't locked with that password. */
    internal fun openedWithPassword(account: String): ByteArray? {
        val wrapKey = passwordKey(account) ?: return null
        val wrap = (docs[KEYS] as? JsonObject)?.get("password") as? JsonObject ?: return null
        fun f(k: String) = wrap[k]?.jsonPrimitive?.contentOrNull
        // Only the key the account uses now: a wrap left from an earlier one is not it.
        if (f("kid") != accountKid()) return null
        return VaultCrypto.unwrapWithPassword(f("kid") ?: return null, f("iv") ?: return null, f("ct") ?: return null, wrapKey, account)
    }

    /** How much of each document was too large to send, since the start. */
    internal var leftBehind by mutableStateOf<Map<String, Int>>(emptyMap())
        private set
    /** When the account last took something from here, since the start. */
    internal var sentAt by mutableStateOf<Long?>(null)
        private set

    @Synchronized private fun leaves(key: String, dropped: Int) { leftBehind = if (dropped > 0) leftBehind + (key to dropped) else leftBehind - key }

    /** `doc` was taken by the service in place of revision `over`: it is what this device goes by until the next pull. */
    @Synchronized internal fun wrote(key: String, doc: JsonObject, over: Long) {
        sentAt = now()
        docs = docs + (key to doc)
        // Which revision a new document got, only the service knows.
        known = if (over > 0) known + (key to Known(doc, over + 1)) else known - key
        prefs.edit().putString(DOCS, JsonObject(docs).toString()).apply()
    }

    private fun storedKey(): ByteArray? {
        val account = harbor.accountId ?: return null
        return prefs.getString(keyName(account), null)?.let { runCatching { VaultCrypto.fromBase64(it) }.getOrNull() }?.takeIf { it.size == 32 }
    }

    internal val keysHere: JsonElement? get() = docs[KEYS]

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

    internal fun usableKey(): ByteArray? = if (status() == VaultStatus.Ready) storedKey() else null

    internal fun store(raw: ByteArray) {
        val account = harbor.accountId ?: return
        prefs.edit().putString(keyName(account), VaultCrypto.toBase64(raw)).apply()
    }

    /** A Harbor sign-out forgets the key and the documents, as the Mac does. */
    fun forget() {
        val e = prefs.edit().remove(DOCS)
        prefs.all.keys.filter { it.startsWith("vaultKey.") || it.startsWith("passwordKey.") || it.startsWith("offeredKey.") }.forEach { e.remove(it) }
        e.apply()
        synchronized(this) { docs = emptyMap(); known = emptyMap() }
        closeOpened()
        pending = null
        leftBehind = emptyMap()
        sentAt = null
    }

    // ------------------------------------------------------------ opening

    /** A sealed document and what it holds. */
    private class Opened(val sealed: JsonObject, val key: ByteArray, val holds: JsonElement)

    /** What was opened, in memory only, for the pages that read it over and over. */
    private val opened = HashMap<String, Opened>()
    /** Raised as they are let go: one being opened meanwhile isn't kept. */
    private var openedTurn = 0

    /** Lets go of everything that was opened: another profile comes, or the account goes. */
    internal fun closeOpened() = synchronized(opened) { openedTurn++; opened.clear() }

    /** The plain contents of a profile's sealed section, or null when absent or not openable here. */
    internal fun open(syncId: String, section: String): JsonElement? {
        val raw = usableKey() ?: return null
        val account = harbor.accountId ?: return null
        val sealed = docs["$syncId:$section"] as? JsonObject ?: return null
        // The profile vault keeps the binding the first vault build used; the sections add their name.
        val context = if (section == "vault") "$account|$syncId" else "$account|$syncId|$section"
        val turn = synchronized(opened) {
            opened[context]?.takeIf { it.sealed === sealed && it.key.contentEquals(raw) }?.let { return it.holds }
            openedTurn
        }
        val holds = openSealed(raw, context, sealed) ?: return null
        synchronized(opened) { if (turn == openedTurn && docs["$syncId:$section"] === sealed) opened[context] = Opened(sealed, raw, holds) }
        return holds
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
    suspend fun recordWatching(syncId: String, cw: JsonObject, resumeKey: String, resume: JsonObject, finishedMovie: Boolean, again: Boolean = false): Boolean {
        val id = cw["id"]?.jsonPrimitive?.contentOrNull ?: return false
        val t = cw["t"]?.jsonPrimitive?.longOrNull ?: System.currentTimeMillis()
        return editSealedIf(syncId, "sealed.watching") { next ->
            // Hours may have gone by, and another device may have it further on or off the list.
            if (again && (keyedSince(next["cw"], id) ?: 0) > t) return@editSealedIf false
            editWatching(next, id, cw, resumeKey, resume, finishedMovie, t)
            true
        }
    }

    /**
     * Ticks a finished episode (`season`/`episode`) or film as watched in the profile's own
     * marks (manual-watched.ts, movie-watched.ts), the ones its Mac keeps for a profile that
     * shares a Stremio login, and takes back an earlier "unwatched" for it.
     */
    suspend fun recordWatched(syncId: String, id: String, season: Int?, episode: Int?, t: Long = System.currentTimeMillis(), again: Boolean = false): Boolean =
        editSealedIf(syncId, "sealed.watched") { next ->
            // Unwatched by hand since then, on another device.
            val key = if (season != null && episode != null) "$id|$season|$episode" else id
            if (again && listOf("episodes", "unwatched", "movies").mapNotNull { keyedSince(next[it], key) }.any { it > t }) return@editSealedIf false
            editWatched(next, id, season, episode, t)
            true
        }

    /**
     * Takes a watched mark back (manual-watched.ts `markUnwatched`, movie-watched.ts): an
     * episode leaves the watched set and joins the unwatched one, with its time, which wins
     * over Stremio's own tick; a film leaves both of its sets.
     */
    suspend fun recordUnwatched(syncId: String, id: String, season: Int?, episode: Int?): Boolean {
        val t = System.currentTimeMillis()
        return editSealed(syncId, "sealed.watched") { next -> editUnwatched(next, id, season, episode, t) }
    }

    /**
     * A film (no `episodes`), or any number of a show's episodes, ticked or unticked in one write under
     * `id`. What is unticked loses its tick under the title's `other` ids too.
     */
    suspend fun recordMarks(syncId: String, id: String, episodes: Collection<Pair<Int, Int>>, on: Boolean, other: List<String> = emptyList()): Boolean {
        val t = System.currentTimeMillis()
        return editSealed(syncId, "sealed.watched") { next ->
            if (episodes.isEmpty()) {
                if (on) editWatched(next, id, null, null, t) else editUnwatched(next, id, null, null, t)
            } else for ((season, episode) in episodes) {
                if (on) editWatched(next, id, season, episode, t) else editUnwatched(next, id, season, episode, t)
            }
            if (!on) for (also in other - id) {
                fun ticked(store: String) = storeItems(JsonObject(next), store).keys
                if (episodes.isEmpty()) { if (also in ticked("movies") + ticked("flags")) editUnwatched(next, also, null, null, t) }
                else ticked("episodes").let { had -> episodes.filter { (s, e) -> "$also|$s|$e" in had } }.forEach { (s, e) -> editUnwatched(next, also, s, e, t) }
            }
        }
    }

    /**
     * Takes titles off the profile's own Continue Watching (cw-dismiss.ts): a dismissal at
     * `t` hides every entry not newer than it, so watching again brings the title back.
     */
    suspend fun recordDismissed(syncId: String, ids: Collection<String>, videoId: String?): Boolean {
        val t = System.currentTimeMillis()
        return editSealed(syncId, "sealed.watching") { next -> editDismissed(next, ids, videoId, t) }
    }

    /** Takes a title, by all its ids, out of the profile's own history: every place in it goes. */
    suspend fun recordCleared(syncId: String, ids: Collection<String>): Boolean {
        val t = System.currentTimeMillis()
        return editSealedIf(syncId, "sealed.watching") { next -> editCleared(next, ids, t) }
    }

    /**
     * Puts titles in or out of the profile's share of a library it shares with others
     * (profile-library.ts `recordLibraryOwnership`): one `{ on, t }` per id in the sealed
     * library's owners map.
     */
    suspend fun recordOwnership(syncId: String, ids: Collection<String>, on: Boolean, t: Long = System.currentTimeMillis()): Boolean =
        editSealed(syncId, "sealed.library") { next -> editOwnership(next, ids, on, t) }

    /**
     * Opens the profile's sealed section, lets `change` edit it, seals and sends it back,
     * again on a conflict. False when this TV can't seal for the account (vault locked); a
     * failure to send (no connection, the server refusing, the section not fitting) is thrown
     * as a [HarborException] so the caller knows the change is not in the cloud.
     */
    internal suspend fun editSealed(syncId: String, section: String, change: (MutableMap<String, JsonElement>) -> Unit): Boolean =
        editSealedIf(syncId, section) { change(it); true }

    /** As editSealed; `change` returning false means nothing to send. */
    internal suspend fun editSealedIf(syncId: String, section: String, change: (MutableMap<String, JsonElement>) -> Boolean): Boolean {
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
        return write(key, account) { value ->
            val sealed = value as? JsonObject
            // A document this key can't open is someone's data: never write over it.
            val payload = if (sealed == null) JsonObject(emptyMap()) else openSealed(raw, context, sealed) as? JsonObject ?: return@write Step.Shut
            val next = payload.toMutableMap()
            if (!change(next)) return@write Step.Nothing
            // Removal records older than 90 days, or beyond the newest 5000, go on every write (keyed-merge.ts).
            // The oldest history goes next if it still does not fit; what is refused outright is not sent in vain.
            // As on the Mac, what is left out here is only left out of the cloud copy: no removal
            // record is written for it, which would delete the entry on every other device.
            val fit = fitForSend(JsonObject(next), System.currentTimeMillis(), SyncLimits.budget(key)) { bytes(seal(it)) } ?: return@write Step.TooLarge
            Step.Send(seal(fit.payload), fit.dropped)
        }
    }

    /** What a change makes of a document as it is. */
    private sealed interface Step {
        /** `dropped`: how many entries stay behind because they don't fit. */
        class Send(val doc: JsonObject, val dropped: Int = 0) : Step
        data object Nothing : Step
        /** This key can't open it. */
        data object Shut : Step
        data object TooLarge : Step
    }

    /**
     * Lets `step` make the next document out of the one there is (null: none) and sends it, again on a conflict.
     * It starts from the document as this device last knew it, which the service takes only while it is still that
     * one. What doesn't lead to a write is never decided by that copy, but by one asked for then.
     */
    private suspend fun write(key: String, account: String, step: (JsonElement?) -> Step): Boolean {
        val had = known[key]
        var remembered = had != null
        suspend fun ask(): Pair<Long, JsonElement?> = at(sync.state().firstOrNull { it.jsonObject["key"]?.jsonPrimitive?.contentOrNull == key }?.jsonObject)
        var (rev, value) = if (had != null) had.rev to had.value else ask()
        var left = 4
        while (left > 0) {
            val next = step(value)
            if (next is Step.Send) {
                // Someone else may have signed in meanwhile: it would go to their account.
                if (harbor.accountId != account) return false
                if (next.dropped > 0) android.util.Log.w("HarborTV", "$key over its size limit: ${next.dropped} oldest entries left out")
                val there = sync.push(key, rev, next.doc) ?: run {
                    // Nor is anything of this account kept for them.
                    if (harbor.accountId == account) { leaves(key, next.dropped); wrote(key, next.doc, rev) }
                    return true
                }
                // A copy that was behind is no other device in the way.
                if (!remembered) left--
                at(there).let { rev = it.first; value = it.second }
            } else if (remembered) {
                ask().let { rev = it.first; value = it.second }
            } else when (next) {
                Step.Shut -> return false
                Step.TooLarge -> { leaves(key, 1); throw tooLarge() }
                else -> return true
            }
            remembered = false
        }
        throw keptRefusing()
    }

    /** A document's revision and what it holds; 0 and null for one that isn't there. */
    private fun at(doc: JsonObject?): Pair<Long, JsonElement?> = (doc?.get("rev")?.jsonPrimitive?.longOrNull ?: 0L) to doc?.get("value")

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
                next[field] = JsonObject((current ?: JsonObject(emptyMap())) + newer.mapValues { (k, e) -> over(current?.get(k), buildJsonObject { put("t", e.t); put("v", e.v) }) })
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
        editSealed(syncId, "vault") { it["stremio"] = over(it["stremio"], buildJsonObject { put("authKey", authKey); put("user", user) }) }

    /**
     * Seals a Stremio sign-in this TV made before its Harbor account into a profile that has none
     * yet, so the profile's other devices sign in with it too. One the profile already has stays:
     * it may be newer, or another device's.
     */
    suspend fun adoptStremio(syncId: String, authKey: String, user: JsonObject): Boolean =
        editSealedIf(syncId, "vault") { next ->
            if (next["stremio"] != null) return@editSealedIf false
            next["stremio"] = buildJsonObject { put("authKey", authKey); put("user", user) }
            true
        }

    /** The profile's own Stremio sign-in, as its Mac sealed it. */
    fun stremioKey(syncId: String): String? = stremioLogin(syncId)?.first

    /** The same with the account it is for, to hand to another profile. */
    fun stremioLogin(syncId: String): Pair<String, JsonObject>? {
        val s = (open(syncId, "vault") as? JsonObject)?.get("stremio") as? JsonObject ?: return null
        val key = (s["authKey"] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() } ?: return null
        return key to (s["user"] as? JsonObject ?: JsonObject(emptyMap()))
    }

    /** The profile's own PIN as its vault carries it; null when it never had one. */
    fun pin(syncId: String): SharedPin? = SharedPin.of(open(syncId, "vault"), "pin")

    /** Seals a PIN set or taken off on this TV, unless another device changed it later. */
    suspend fun writePin(syncId: String, pin: SharedPin): Boolean =
        editSealedIf(syncId, "vault") { next ->
            if (!pin.newerThan(SharedPin.of(JsonObject(next), "pin"))) return@editSealedIf false
            next["pin"] = over(next["pin"], pin.json())
            true
        }

    /** Takes the parent PIN off a kid profile everywhere; false when this TV can't open its vault. */
    suspend fun clearParentPin(syncId: String, now: Long = System.currentTimeMillis()): Boolean =
        editSealedIf(syncId, "vault") { next ->
            val set = SharedPin.of(JsonObject(next), "parentPin")
            if (set?.hash == null) return@editSealedIf false
            next["parentPin"] = over(next["parentPin"], SharedPin(maxOf(now, set.t + 1), null).json())
            true
        }

    /** The hash of the PIN a grown-up set on the Mac to hold a kid profile, if any. */
    fun parentPin(syncId: String): String? = parentPinOf(open(syncId, "vault"))

    /** The profile's plain settings as its Mac syncs them (the `settings` section): never the machine's own. */
    fun settings(syncId: String): JsonObject? = docs["$syncId:settings"] as? JsonObject

    /** How the profile's Home is arranged on its Mac (the `home` section, its homeRows). */
    fun home(syncId: String): JsonObject? = docs["$syncId:home"] as? JsonObject

    /** The streaming services the profile ticked (the `services` section, the `streaming` field of its settings). */
    fun services(syncId: String): JsonObject? = docs["$syncId:services"] as? JsonObject

    /** A sealed setting of the profile, such as the TMDB key its Mac holds (vault-section.ts). */
    fun sealedSetting(syncId: String, field: String): String? =
        ((open(syncId, "vault") as? JsonObject)?.get("settings") as? JsonObject)?.get(field)
            ?.let { it as? JsonPrimitive }?.contentOrNull?.takeIf { it.isNotBlank() }

    /** Which titles the profile put in (or took out of) the library it shares. */
    fun owners(syncId: String): Map<String, OwnerRecord> =
        storeItems(open(syncId, "sealed.library"), "owners").mapNotNull { (id, e) ->
            val v = e["v"] as? JsonObject ?: return@mapNotNull null
            val on = v["on"]?.jsonPrimitive?.contentOrNull?.toBooleanStrictOrNull() ?: return@mapNotNull null
            id to OwnerRecord(on, v["t"]?.jsonPrimitive?.longOrNull ?: e["t"]?.jsonPrimitive?.longOrNull ?: 0L)
        }.toMap()

    /** The watchlist and addons of a profile without a Stremio login (private-sections.ts `titles`, `addons`). */
    internal fun titles(syncId: String): List<KeptTitle> = titlesOf(open(syncId, "sealed.library"))
    fun addons(syncId: String): List<AddonEntry> = addonsOf(open(syncId, "sealed.library"))

    suspend fun recordTitle(syncId: String, m: Meta, forms: Collection<String>, on: Boolean): Boolean =
        editSealed(syncId, "sealed.library") { next -> editTitle(next, m, forms, on, System.currentTimeMillis()) }

    /** Drops from the lists what has gone into the profile's Stremio account. */
    suspend fun recordCarried(syncId: String, titles: Collection<String>, addons: Collection<String>): Boolean =
        editSealed(syncId, "sealed.library") { next -> editCarried(next, titles, addons, System.currentTimeMillis()) }

    suspend fun recordAddons(syncId: String, before: List<AddonEntry>, after: List<AddonEntry>): Boolean =
        editSealed(syncId, "sealed.library") { next -> editAddons(next, before, after, System.currentTimeMillis()) }

    /** The profile's own watched marks, as raw keys per store; empty for the primary, whose marks are Stremio's. */
    fun watchedMarks(syncId: String): WatchedMarks {
        val payload = open(syncId, "sealed.watched")
        return WatchedMarks(
            episodes = storeItems(payload, "episodes").keys,
            unwatched = storeItems(payload, "unwatched").keys,
            movies = storeItems(payload, "movies").keys + storeItems(payload, "flags").keys,
        )
    }

    /** The profile's own Continue Watching (local-cw.ts entries), newest first, without dismissed ones, or finished ones but for a show's episode where `finished` asks for it. */
    fun privateContinue(syncId: String, finished: Boolean = false, point: (String) -> Double?): List<LibItem> =
        privateContinueOf(open(syncId, "sealed.watching"), point, finished) { open(syncId, "sealed.watched") }

    /** Where the profile last was in each title it keeps to itself, finished ones too. */
    fun privatePlaces(syncId: String): List<LibItem> = privatePlacesOf(open(syncId, "sealed.watching"))

    private fun num(e: JsonElement?): Long? = (e as? JsonPrimitive)?.let { it.longOrNull ?: it.doubleOrNull?.toLong() }

    // ------------------------------------------------------------ settings set on this TV

    /**
     * Writes the profile's plain `settings` document: `change` gets what the service holds now, or
     * `seed()` for a profile that has none, and returns the whole next document. The Mac replaces
     * its copy with what it pulls (layout-sync/sections.ts), so every field goes, not only the
     * changed ones. Again on a conflict. False when there is no Harbor account to write to; a
     * failure to send throws a [HarborException].
     */
    suspend fun writeSettings(syncId: String, seed: () -> JsonObject, change: (JsonObject) -> JsonObject): Boolean =
        writePlain("$syncId:settings", seed, change)

    /** The same for the profile's `home` document. */
    suspend fun writeHome(syncId: String, change: (JsonObject) -> JsonObject): Boolean =
        writePlain("$syncId:home", { HOME_ROWS }, change)

    /** Which streaming services the profile ticked; what isn't known among them stays. */
    suspend fun writeServices(syncId: String, ticked: JsonObject): Boolean =
        writePlain("$syncId:services", { JsonObject(emptyMap()) }) { JsonObject(it + ticked) }

    internal suspend fun writePlain(key: String, seed: () -> JsonObject, change: (JsonObject) -> JsonObject): Boolean {
        val account = harbor.accountId ?: return false
        return write(key, account) { value ->
            val next = change(value as? JsonObject ?: seed())
            if (next.toString().toByteArray().size > SyncLimits.limit(key)) Step.TooLarge else Step.Send(next)
        }
    }

    /**
     * Puts a key typed on this TV (`tmdbKey` and the other sealed settings) in the profile's vault,
     * where its Mac keeps its own (vault-section.ts `settings`), or takes it out when null. The Mac
     * takes a key it doesn't have yet; one it has stays, as with every key it is sent.
     */
    suspend fun writeSealedSetting(syncId: String, field: String, value: String?): Boolean =
        editSealedIf(syncId, "vault") { next ->
            val settings = ((next["settings"] as? JsonObject) ?: JsonObject(emptyMap())).toMutableMap()
            val want = value?.takeIf { it.isNotBlank() }
            if ((settings[field] as? JsonPrimitive)?.contentOrNull == want) return@editSealedIf false
            if (want == null) settings.remove(field) else settings[field] = JsonPrimitive(want)
            // As the Mac builds it: no `settings` when nothing in it holds anything.
            if (settings.isEmpty()) next.remove("settings") else next["settings"] = JsonObject(settings)
            true
        }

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
        val state = sync.state()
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
    internal suspend fun editLink(change: suspend (MutableMap<String, JsonElement>, MutableMap<String, JsonElement>) -> Unit) {
        var current: JsonObject? = sync.state().firstOrNull { it.jsonObject["key"]?.jsonPrimitive?.contentOrNull == LINK }?.jsonObject
        repeat(4) {
            val rev = current?.get("rev")?.jsonPrimitive?.longOrNull ?: 0L
            val value = current?.get("value") as? JsonObject
            val now = now()
            fun fresh(k: String) = ((value?.get(k) as? JsonObject) ?: JsonObject(emptyMap())).filterValues {
                val at = (it as? JsonObject)?.get("at")?.jsonPrimitive?.longOrNull ?: return@filterValues false
                now - at < LINK_TTL_MS
            }.toMutableMap()
            val requests = fresh("requests")
            val responses = fresh("responses")
            change(requests, responses)
            // What a newer Harbor put beside them stays, and the document with it.
            val rest = value.orEmpty() - "requests" - "responses"
            val next = if (rest.isNotEmpty()) JsonObject(rest + mapOf("requests" to JsonObject(requests), "responses" to JsonObject(responses)))
            else if (requests.isEmpty() && responses.isEmpty()) null
            else buildJsonObject { put("requests", JsonObject(requests)); put("responses", JsonObject(responses)) }
            current = sync.push(LINK, rev, next) ?: return
        }
        throw keptRefusing()
    }

    companion object {
        private const val DOCS = "vaultDocs"
        internal const val KEYS = "account:vaultkeys"
        private const val LINK = "account:vaultlink"
        private const val LINK_TTL_MS = 15 * 60_000L
        private val SECTIONS = listOf("vault", "sealed.library", "sealed.watching", "sealed.watched", "settings", "home", "services")
        /** How long a shown code stays good; a new one is asked for a little before. */
        const val CODE_LIFETIME_MS = LINK_TTL_MS - 60_000L
    }
}

/** The service's documents as the vault reads and writes them; a test hands in its own. */
interface SyncDocs {
    suspend fun state(): JsonArray
    /** Null when taken; otherwise the server's current document, written on a stale revision. */
    suspend fun push(key: String, baseRev: Long, value: JsonElement?): JsonObject?
}

internal class HarborSyncDocs(private val harbor: HarborAccount) : SyncDocs {
    override suspend fun state(): JsonArray = harbor.state()
    override suspend fun push(key: String, baseRev: Long, value: JsonElement?): JsonObject? = harbor.push(key, baseRev, value)
}
