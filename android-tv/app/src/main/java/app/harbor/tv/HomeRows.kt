package app.harbor.tv

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

/*
 * The one thing the TV takes from the Mac's `home` document (its homeRows): whether a row says
 * which addon it comes from. The document is the Mac's own arrangement of Home, so a change
 * here keeps every other field as it came.
 */

/** The Mac's name for it, off unless it is on. */
internal const val ADDON_NAMES = "addonNames"

internal fun addonNamesOn(home: JsonObject?): Boolean = (home?.get(ADDON_NAMES) as? JsonPrimitive)?.booleanOrNull ?: false

/** The Mac's homeRows for a profile that has none synced yet (settings/defaults.ts). */
internal val HOME_ROWS: JsonObject = JsonObject(mapOf(
    "order" to JsonArray(emptyList()), "hidden" to JsonArray(emptyList()), "renamed" to JsonObject(emptyMap()),
    "numerals" to JsonArray(emptyList()), "heroSource" to JsonNull, "customSources" to JsonArray(emptyList()),
    "listRows" to JsonArray(emptyList()), "playButtonSquare" to JsonPrimitive(false), "secondaryMoreInfo" to JsonPrimitive(false),
    "cwTop" to JsonPrimitive(false), ADDON_NAMES to JsonPrimitive(false),
))

/** What stands beside a row's name, as the Mac has it: nothing where the name says it already. */
internal fun addonLabel(title: String, addon: String?): String? =
    addon?.trim()?.takeIf { it.isNotEmpty() && !title.contains(it, ignoreCase = true) }
