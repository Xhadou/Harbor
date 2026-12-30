package app.harbor.core.picker

import app.harbor.core.streams.AddonDescriptor
import app.harbor.core.streams.array
import app.harbor.core.streams.at
import app.harbor.core.streams.obj
import app.harbor.core.streams.text
import app.harbor.tv.addonBase
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject

/** An installed addon, as far as asking it for sources goes. */
data class Addon(
    /** Its address without the manifest; what follows a "?" stays (`addonBase`). */
    val base: String,
    val name: String,
    val resources: List<Resource>,
    /** The manifest's id ("com.linvo.cinemeta"); empty when it gave none. Ranking tells addons apart by it. */
    val id: String = "",
) {
    data class Resource(val name: String, val types: List<String>?, val prefixes: List<String>?) {
        /** None named is any. */
        internal fun takes(id: String): Boolean = prefixes.isNullOrEmpty() || prefixes.any(id::startsWith)
    }

    fun has(resource: String): Boolean = resources.any { it.name == resource }

    fun serves(resource: String, type: String, id: String): Boolean =
        resources.any { it.name == resource && (it.types == null || type in it.types) && it.takes(id) }

    val givesStreams: Boolean get() = has("stream")

    /** The addon as the ranking knows it. */
    val ranked: AddonDescriptor get() = AddonDescriptor(id.ifEmpty { null }, name, resources.map { it.name }, base)

    /** What a title keeps of the addon that listed it: never the address itself, which can hold a key. */
    val origin: String? get() = origin(base)

    /** The types it takes `id` under for sources. */
    internal fun streamTypes(id: String): List<String> =
        resources.filter { it.name == "stream" && it.takes(id) }.flatMap { it.types.orEmpty() }.distinct()

    companion object {
        private val builtIn = setOf("https://v3-cinemeta.strem.io", "https://anime-kitsu.strem.fun")

        fun origin(base: String): String? = if (base in builtIn) null else PlayedSource.digest(base)

        /** An entry of the account's addon list; null when it can't be read. */
        fun of(json: JsonElement): Addon? {
            val url = json.at("transportUrl").text ?: return null
            val manifest = json.at("manifest").obj ?: return null
            val types = strings(manifest["types"])
            val prefixes = strings(manifest["idPrefixes"])
            val resources = manifest["resources"].array ?: return null
            return Addon(
                base = addonBase(url),
                name = manifest["name"].text ?: "Addon",
                resources = resources.map { r ->
                    val name = (if (r is JsonObject) r["name"] else r).text ?: return null
                    Resource(name, strings(r.at("types")) ?: types, strings(r.at("idPrefixes")) ?: prefixes)
                },
                id = manifest["id"].text ?: "",
            )
        }

        private fun strings(j: JsonElement?): List<String>? = j.takeIf { it !is JsonNull }.array?.mapNotNull { it.text }
    }
}
