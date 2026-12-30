package app.harbor.tv

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/* Reading a descriptor as the Mac reads it: a string, number or boolean is text. */

internal fun JsonElement?.addonText(): String? = (this as? JsonPrimitive)?.contentOrNull
internal fun JsonObject.addonText(k: String): String? = this[k].addonText()
/** Text that isn't blank. */
internal fun JsonObject.addonContent(k: String): String? = addonText(k)?.takeIf { it.isNotBlank() }
internal fun JsonObject.addonObj(k: String): JsonObject? = this[k] as? JsonObject
internal fun JsonObject.addonList(k: String): List<JsonElement> = (this[k] as? JsonArray).orEmpty()
internal fun JsonObject.addonStrings(k: String): List<String>? = (this[k] as? JsonArray)?.mapNotNull { it.addonText() }
/** true or false, also written as a word. */
internal fun JsonObject.addonFlag(k: String): Boolean? = when (addonText(k)) { "true" -> true; "false" -> false; else -> null }
internal fun JsonObject.addonInt(k: String): Int? = addonText(k)?.toIntOrNull()

/** The names of what it answers for. */
fun AddonManager.resources(a: JsonObject): List<String> = a.addonObj("manifest")?.addonList("resources").orEmpty().mapNotNull { r ->
    (r as? JsonPrimitive)?.takeIf { it.isString }?.content ?: (r as? JsonObject)?.addonText("name")
}

fun AddonManager.isAdult(a: JsonObject): Boolean {
    val m = a.addonObj("manifest")
    val hint = m?.addonObj("behaviorHints")?.get("adult") as? JsonPrimitive
    return (hint != null && !hint.isString && hint.content == "true") || AdultText.matches(m?.addonText("id"), m?.addonText("name"))
}

/** Two that every Stremio account has and that nobody manages. */
fun AddonManager.isAlwaysHidden(a: JsonObject): Boolean = idOf(a) in setOf("org.stremio.opensubtitles", "com.opensubtitles.v3")

/** The addon's logo; one written relative to its address is found from there (addon-logo.tsx). */
fun AddonManager.logo(a: JsonObject): String? {
    val logo = a.addonObj("manifest")?.addonText("logo")?.trim()
    if (logo.isNullOrEmpty()) return null
    if (logo.startsWith("http:", ignoreCase = true) || logo.startsWith("https:", ignoreCase = true)) return logo
    if (logo.startsWith("data:", ignoreCase = true)) return null
    return urlOf(a)?.toHttpUrlOrNull()?.resolve(logo)?.toString()
}

/**
 * Its page of options with the options it has now, which are in its address (`manifestToConfigureUrl`).
 * They may hold a key: this goes to the addon's own site, from this device, and nowhere else.
 */
fun AddonManager.optionsPage(url: String): String? {
    val at = url.lastIndexOf("manifest.json", ignoreCase = true)
    if (at < 0) return null
    val end = at + "manifest.json".length
    if (end != url.length && url[end] != '?') return null
    return url.substring(0, at) + "configure"
}

/** The address without what can be a key: "https://host/…/manifest.json". */
fun AddonManager.maskedUrl(url: String): String {
    val parts = Regex("^([A-Za-z][A-Za-z0-9+.\\-]*)://([^/?#]*)").find(url)
    val at = parts?.groupValues?.get(2)?.substringAfterLast('@').orEmpty()
    val host = if (at.startsWith("[")) at.substringBefore(']') + "]" else at.substringBefore(':')
    if (parts == null || host.isEmpty()) return "••••••••••••••••"
    return "${parts.groupValues[1]}://$host/…/manifest.json"
}

/** As Stremio's own link to an addon. */
fun AddonManager.stremioLink(url: String): String {
    val at = url.indexOf("://")
    return if (at < 0) url else "stremio://" + url.substring(at + 3)
}
