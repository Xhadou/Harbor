package app.harbor.tv

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import okhttp3.OkHttpClient
import okhttp3.Request

/** One addon in Stremio's catalogue, and the descriptor Stremio would install for it. */
class CatalogAddon(
    val id: String,
    val name: String,
    val description: String,
    val transportUrl: String,
    val official: Boolean,
    val configurable: Boolean,
    val needsSetup: Boolean,
    val descriptor: JsonObject,
) {
    /** Installed already: by the addon, whatever options its installed address carries. */
    fun installedIn(installedIds: Set<String>): Boolean = id in installedIds
}

sealed interface CatalogResult {
    class Loaded(val addons: List<CatalogAddon>) : CatalogResult
    /** Neither list could be read: the page says so instead of showing nothing. */
    class Failed(val note: String) : CatalogResult
}

/**
 * Stremio's addon catalogue, as its own apps show it: Cinemeta serves it as two `addon_catalog`
 * lists, Stremio's own addons and the community's. Official first, each addon once.
 */
object AddonCatalog {
    private const val BASE = "https://v3-cinemeta.strem.io/addon_catalog/all"
    private val LISTS = listOf("$BASE/official.json" to true, "$BASE/community.json" to false)

    suspend fun fetch(client: OkHttpClient): CatalogResult = coroutineScope {
        val lists = LISTS.map { (url, official) -> async { runCatching { parse(get(client, url), official) }.getOrNull() } }.map { it.await() }
        if (lists.all { it == null }) return@coroutineScope CatalogResult.Failed("Stremio's catalogue can't be reached right now. Check the connection, then try again.")
        val seen = HashSet<String>()
        CatalogResult.Loaded(lists.filterNotNull().flatten().filter { seen.add(it.id) })
    }

    private suspend fun get(client: OkHttpClient, url: String): String = withContext(Dispatchers.IO) {
        client.newCall(Request.Builder().url(url).header("Accept", "application/json").build()).execute().use {
            check(it.isSuccessful) { "HTTP ${it.code}" }
            it.body!!.string()
        }
    }

    /** One list's addons; throws when the text isn't a catalogue at all. */
    internal fun parse(text: String, official: Boolean): List<CatalogAddon> {
        val addons = (Parser.parseToJsonElement(text) as JsonObject)["addons"] as JsonArray
        return addons.mapNotNull { el ->
            val d = el as? JsonObject ?: return@mapNotNull null
            val url = AddonManager.urlOf(d) ?: return@mapNotNull null
            val m = d["manifest"] as? JsonObject ?: return@mapNotNull null
            val id = AddonManager.idOf(d) ?: return@mapNotNull null
            CatalogAddon(
                id = id, name = AddonManager.nameOf(d),
                description = shortly((m["description"] as? JsonPrimitive)?.contentOrNull.orEmpty()),
                transportUrl = url, official = official,
                configurable = AddonManager.configurable(d), needsSetup = AddonManager.needsSetup(d),
                descriptor = d,
            )
        }
    }

    // A row's line, not a page: the first sentence, and no more than a line and a half of it.
    private fun shortly(s: String): String {
        val one = s.replace(Regex("\\s+"), " ").trim()
        val sentence = Regex("^(.+?[.!?])(\\s|$)").find(one)?.groupValues?.get(1) ?: one
        return if (sentence.length <= 110) sentence else sentence.take(108).substringBeforeLast(' ') + "…"
    }
}
