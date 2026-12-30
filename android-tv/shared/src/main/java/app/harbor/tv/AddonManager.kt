package app.harbor.tv

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject

/*
 * A Stremio addon collection, changed as Stremio changes it: the whole list, in order, each
 * descriptor kept as it came so fields this app doesn't know survive the write. An addon is known
 * by its address, not its id: one addon can be installed twice with different options.
 */
object AddonManager {
    const val CINEMETA_ID = "com.linvo.cinemeta"

    private fun JsonObject.text(k: String) = (this[k] as? JsonPrimitive)?.contentOrNull
    private fun JsonObject.obj(k: String) = this[k] as? JsonObject

    fun urlOf(a: JsonObject): String? = a.text("transportUrl")
    fun idOf(a: JsonObject): String? = a.obj("manifest")?.text("id")
    fun nameOf(a: JsonObject): String = a.obj("manifest")?.text("name")?.takeIf { it.isNotBlank() } ?: "Addon"

    /** Stremio's own protected addons, and Cinemeta, which every page of titles needs. */
    fun isProtected(a: JsonObject): Boolean =
        (a.obj("flags")?.get("protected") as? JsonPrimitive)?.booleanOrNull == true || idOf(a) == CINEMETA_ID

    private fun hint(a: JsonObject, k: String) = (a.obj("manifest")?.obj("behaviorHints")?.get(k) as? JsonPrimitive)?.booleanOrNull == true
    fun configurable(a: JsonObject): Boolean = hint(a, "configurable") || hint(a, "configurationRequired")
    fun needsSetup(a: JsonObject): Boolean = hint(a, "configurationRequired")

    /** What the addon gives, in a few words: "Titles · Sources · Subtitles". */
    fun gives(a: JsonObject): String {
        val names = (a.obj("manifest")?.get("resources") as? JsonArray).orEmpty().mapNotNull { r ->
            (r as? JsonPrimitive)?.contentOrNull ?: (r as? JsonObject)?.text("name")
        }.toSet()
        val catalogs = (a.obj("manifest")?.get("catalogs") as? JsonArray).orEmpty().isNotEmpty()
        return listOfNotNull(
            "Titles".takeIf { catalogs || "catalog" in names },
            "Sources".takeIf { "stream" in names },
            "Subtitles".takeIf { "subtitles" in names },
        ).joinToString(" · ")
    }

    /** Moves the addon at [url] one place up ([by] -1) or down (+1); at an end, nothing moves. */
    fun move(list: List<JsonObject>, url: String, by: Int): List<JsonObject> {
        val i = list.indexOfFirst { urlOf(it) == url }
        val j = i + by
        if (i < 0 || j !in list.indices) return list
        return list.toMutableList().also { it[i] = list[j]; it[j] = list[i] }
    }

    /** The list without the addon at [url]; null when it can't be removed or isn't there. */
    fun remove(list: List<JsonObject>, url: String, keepProtected: Boolean = true): List<JsonObject>? {
        val a = list.firstOrNull { urlOf(it) == url } ?: return null
        if (keepProtected && isProtected(a)) return null
        return list.filter { it !== a }
    }

    /** [with] in the place of the addon at [url] (its options set again); a second copy of it elsewhere goes. */
    fun replace(list: List<JsonObject>, url: String, with: JsonObject): List<JsonObject> {
        val i = list.indexOfFirst { urlOf(it) == url }
        if (i < 0) return list
        val newUrl = urlOf(with)
        return list.mapIndexedNotNull { j, a ->
            when {
                j == i -> with
                urlOf(a) == newUrl -> null
                else -> a
            }
        }
    }

    /** The list with [a] at its end, as Stremio adds one; null when that address is installed already. */
    fun add(list: List<JsonObject>, a: JsonObject): List<JsonObject>? =
        if (list.any { urlOf(it) == urlOf(a) }) null else list + a

    /**
     * An addon's address as typed, pasted or sent from a phone, made into its manifest's:
     * `stremio://` is https, an options page's address gives way to the manifest beside it.
     * Null when it isn't a web address.
     */
    fun normalise(input: String): String? {
        var raw = input.trim()
        if (raw.isEmpty() || raw.any { it.isWhitespace() }) return null
        if (raw.startsWith("stremio://", ignoreCase = true)) raw = "https://" + raw.substring("stremio://".length)
        else if (!raw.contains("://")) raw = "https://$raw"
        if (!raw.startsWith("https://", ignoreCase = true) && !raw.startsWith("http://", ignoreCase = true)) return null
        raw = raw.replace(Regex("/#/configure/?$", RegexOption.IGNORE_CASE), "")
            .replace(Regex("/configure/?$", RegexOption.IGNORE_CASE), "")
            .trimEnd('/')
        if (!Regex("manifest\\.json(\\?.*)?$", RegexOption.IGNORE_CASE).containsMatchIn(raw)) raw = "$raw/manifest.json"
        val host = raw.substringAfter("://").substringBefore('/').substringBefore('?')
        if (!host.contains('.') && !host.startsWith("127.0.0.1") && !host.startsWith("localhost")) return null
        return raw
    }

    /**
     * Where the addon's options are set: its own `/configure` page, without the path an installed
     * addon is configured with, which can hold a key (Torrentio's debrid key) and goes to the phone.
     */
    fun configurePage(transportUrl: String): String {
        val scheme = transportUrl.substringBefore("://").lowercase()
        val host = transportUrl.substringAfter("://").substringBefore('/').substringBefore('?').substringBefore('#').substringAfterLast('@')
        return "$scheme://$host/configure"
    }

    /** A descriptor for a manifest fetched from [url], as Stremio installs one; null when it isn't an addon's. */
    fun descriptor(url: String, manifest: JsonObject): JsonObject? {
        if (manifest.text("id").isNullOrBlank() || manifest.text("name").isNullOrBlank()) return null
        return buildJsonObject {
            put("transportUrl", url)
            put("transportName", "http")
            put("manifest", manifest)
            putJsonObject("flags") { put("official", false); put("protected", false) }
        }
    }
}

/** Where a profile's addons are kept, as Stremio describes them, in order. */
interface AddonShelf {
    /** Tells one shelf from another. */
    val id: String
    val stremio: Boolean
    suspend fun read(): List<JsonObject>
    suspend fun write(before: List<JsonObject>, next: List<JsonObject>)
}

/** The Stremio account's own collection. */
class StremioShelf(private val key: String) : AddonShelf {
    override val id get() = key
    override val stremio get() = true
    override suspend fun read() = Stremio.addonCollection(key)
    override suspend fun write(before: List<JsonObject>, next: List<JsonObject>) = Stremio.addonCollectionSet(key, next)
}

/**
 * The addons of a profile without a Stremio login: sealed in its Harbor account as addresses and
 * names. What each addon says of itself is asked of the addon, once while the app runs; one that
 * doesn't answer keeps its place in the list and is asked again the next time.
 */
class HarborShelf(private val vault: Vault, private val syncId: String) : AddonShelf {
    override val id get() = "harbor:$syncId"
    override val stremio get() = false

    override suspend fun read(): List<JsonObject> = coroutineScope {
        vault.addons(syncId).map { a -> async { described[a.url] ?: ask(a.url) ?: bare(a) } }.awaitAll()
    }

    override suspend fun write(before: List<JsonObject>, next: List<JsonObject>) {
        next.forEach { a -> AddonManager.urlOf(a)?.takeIf { (a["manifest"] as? JsonObject)?.containsKey("resources") == true }?.let { described[it] = a } }
        if (!vault.recordAddons(syncId, entries(before), entries(next))) throw IllegalStateException("not sealed")
    }

    private suspend fun ask(url: String): JsonObject? =
        runCatching { AddonManager.descriptor(url, Parser.parseToJsonElement(Net.get(url)) as JsonObject) }.getOrNull()?.also { described[url] = it }

    private fun bare(a: AddonEntry) = buildJsonObject {
        put("transportUrl", a.url)
        putJsonObject("manifest") { put("id", a.id); put("name", a.name) }
    }

    companion object {
        private val described = java.util.concurrent.ConcurrentHashMap<String, JsonObject>()

        internal fun entries(list: List<JsonObject>): List<AddonEntry> = list.mapIndexedNotNull { i, a ->
            AddonEntry(AddonManager.urlOf(a) ?: return@mapIndexedNotNull null, AddonManager.idOf(a) ?: return@mapIndexedNotNull null, AddonManager.nameOf(a), i)
        }
    }
}

/**
 * The active profile's addon collection, as the Settings pages show and change it. Every change
 * reads the collection fresh and applies itself to that, so what another device changed since the
 * page opened isn't written over; [applied] then gets the list as it is now.
 */
class AddonCollection(
    private val scope: CoroutineScope,
    private val thisDevice: String,
    private val shelf: () -> AddonShelf?,
    private val desk: () -> AddonDesk,
    private val applied: (List<JsonObject>) -> Unit,
) {
    /** The collection in order; null until it is read for this profile. */
    var list by mutableStateOf<List<JsonObject>?>(null)
        private set
    /** What is on this device alone, until Harbor's list can be written. */
    val here: List<JsonObject> get() = desk().here
    /** Both, as they are asked. */
    val all: List<JsonObject>? get() = list?.let { it + here }
    /** True when the collection couldn't be read. */
    var unreadable by mutableStateOf(false)
        private set
    private var listFor: String? = null
    /** A few words on the last change. */
    var notice by mutableStateOf<String?>(null)
        private set
    /** The address being added or changed, while it is. */
    var working by mutableStateOf<String?>(null)
        private set
    /** The address the last change was refused or failed for. */
    var failedAt by mutableStateOf<String?>(null)
        private set
    /** Stremio's catalogue; null while it is fetched. */
    var catalog by mutableStateOf<CatalogResult?>(null)
        private set
    private var catalogJob: Job? = null
    // An addon given new options gets a new address; its page follows it there.
    private val moved = HashMap<String, String>()
    private var noticeJob: Job? = null

    /** Whether the addons are a Stremio account's, rather than kept by Harbor. */
    val stremio: Boolean get() = shelf()?.stremio == true

    fun follow(url: String): String {
        var u = url
        repeat(8) { u = moved[u] ?: return u }
        return u
    }

    private fun say(text: String) {
        notice = text
        noticeJob?.cancel()
        noticeJob = scope.launch { kotlinx.coroutines.delay(8_000); if (notice == text) notice = null }
    }

    /** The list was written from elsewhere in the app. */
    internal fun took(shelf: String, now: List<JsonObject>) {
        if (listFor == shelf && list != null && working == null) list = now
    }

    /** Reads the collection, unless it was read for this profile already and [fresh] isn't asked. */
    fun load(fresh: Boolean = false) {
        val from = shelf() ?: return
        val k = from.id
        if (!fresh && listFor == k && list != null) return
        if (listFor != k) list = null
        listFor = k
        unreadable = false
        scope.launch {
            runCatching { from.read() }
                .onSuccess { if (shelf()?.id == k) list = it }
                .onFailure { if (shelf()?.id == k && list == null) unreadable = true }
        }
    }

    fun loadCatalog() {
        if (catalog is CatalogResult.Loaded || catalogJob?.isActive == true) return
        catalog = null
        catalogJob = scope.launch { catalog = AddonCatalog.fetch(Net.client) }
    }

    /** A change that is refused, with the words that say why. */
    private class Refused(message: String) : Exception(message)

    /** [keeps]: what [edit] put at the end stays on this device where Harbor's list can't be written. */
    private fun change(at: String, done: (List<JsonObject>) -> String, keeps: Boolean = false, edit: suspend (List<JsonObject>) -> List<JsonObject>) {
        val on = shelf() ?: return
        val k = on.id
        if (working != null) return
        working = at
        failedAt = null
        scope.launch {
            var edited: List<JsonObject>? = null
            val result = runCatching {
                val now = on.read()
                val next = edit(now)
                edited = next
                on.write(now, next)
                next
            }
            working = null
            if (shelf()?.id != k) return@launch
            result.onSuccess { next ->
                list = next; listFor = k; unreadable = false
                applied(next)
                say(done(next))
            }.onFailure {
                val found = edited?.lastOrNull()
                if (keeps && found != null && !on.stremio) {
                    desk().keep(found)
                    return@launch say("${AddonManager.nameOf(found)} is added, on $thisDevice only for now. It goes to your Harbor account as soon as that can be saved.")
                }
                failedAt = at
                say((it as? Refused)?.message ?: if (on.stremio) "Stremio didn't take the change. Check the connection, then try again." else "Couldn't save the change. Check the connection, and that $thisDevice is unlocked in Settings › Connections & keys.")
            }
        }
    }

    fun move(url: String, by: Int) {
        val now = list ?: return
        val i = now.indexOfFirst { AddonManager.urlOf(it) == url }
        if (i + by !in now.indices) return say(if (by < 0) "It's first already." else "It's last already.")
        change(url, { if (by < 0) "Moved up." else "Moved down." }) { fresh ->
            AddonManager.move(fresh, url, by).takeIf { it !== fresh } ?: throw Refused("It can't move further.")
        }
    }

    fun remove(url: String, name: String) {
        here.firstOrNull { AddonManager.urlOf(it) == url }?.let { a ->
            scope.launch { if (desk().remove(a)) say("$name is removed.") }
            return
        }
        change(url, { "$name is removed." }) { AddonManager.remove(it, url, keepProtected = stremio) ?: throw Refused("Stremio keeps this addon.") }
    }

    /** Installs the addon at [address] (typed, pasted, or sent from a phone). */
    fun install(address: String) {
        val url = AddonManager.normalise(address) ?: return say(NOT_AN_ADDRESS)
        change(url, { "${AddonManager.nameOf(it.last())} is added." }, keeps = true) { list ->
            AddonManager.add(list, manifestAt(url)) ?: throw Refused("That addon is installed already.")
        }
    }

    /** Installs one from Stremio's catalogue, as it is listed there. */
    fun install(entry: CatalogAddon) =
        change(entry.transportUrl, { "${entry.name} is added." }, keeps = true) { AddonManager.add(it, entry.descriptor) ?: throw Refused("${entry.name} is installed already.") }

    /** The addon at [url] with the options in [address], in the same place. */
    fun reconfigure(url: String, address: String) {
        val to = AddonManager.normalise(address) ?: return say(NOT_AN_ADDRESS)
        here.firstOrNull { AddonManager.urlOf(it) == url }?.let { return reconfigureHere(it, url, to) }
        change(url, { moved[url] = to; "Its options are saved." }) { list ->
            val old = list.firstOrNull { AddonManager.urlOf(it) == url } ?: throw Refused("That addon has been removed.")
            val d = manifestAt(to)
            if (AddonManager.idOf(d) != AddonManager.idOf(old)) throw Refused("That address is for a different addon.")
            // The new address and manifest; Stremio's flags as they were.
            AddonManager.replace(list, url, JsonObject(old + d.filterKeys { it == "transportUrl" || it == "manifest" }))
        }
    }

    private fun reconfigureHere(old: JsonObject, url: String, to: String) {
        if (working != null) return
        working = url
        scope.launch {
            val d = runCatching { manifestAt(to) }
            working = null
            val found = d.getOrElse { return@launch say(it.message.orEmpty()) }
            if (AddonManager.idOf(found) != AddonManager.idOf(old)) return@launch say("That address is for a different addon.")
            moved[url] = to
            desk().keep(found, managed = url)
            say("Its options are saved.")
        }
    }

    private suspend fun manifestAt(url: String): JsonObject = runCatching {
        AddonManager.descriptor(url, Parser.parseToJsonElement(Net.get(url)) as JsonObject)
    }.getOrNull() ?: throw Refused("Nothing at that address answered as an addon. Check it, then try again.")

    private companion object {
        const val NOT_AN_ADDRESS = "That isn't an addon's address. It ends in manifest.json, or starts with stremio://."
    }
}
