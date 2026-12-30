package app.harbor.core.picker

import java.util.Locale
import java.util.MissingResourceException

/** The setting for "the title's own language" (audio-language.ts). */
internal const val originalLanguage = "Original"

/** ISO 639-2 bibliographic codes, which Java only knows by their terminology twins. */
private val bibliographic = mapOf(
    "fre" to "fra", "ger" to "deu", "chi" to "zho", "dut" to "nld", "gre" to "ell", "per" to "fas", "rum" to "ron",
    "cze" to "ces", "slo" to "slk", "alb" to "sqi", "arm" to "hye", "baq" to "eus", "bur" to "mya", "geo" to "kat",
    "ice" to "isl", "mac" to "mkd", "mao" to "mri", "may" to "msa", "wel" to "cym", "tib" to "bod",
)

private val threeToTwo: Map<String, String> by lazy {
    Locale.getISOLanguages().mapNotNull { l -> try { Locale(l).isO3Language to l } catch (_: MissingResourceException) { null } }.toMap()
}

/** One key per language, whatever the source wrote: "eng", "en", "en-US" and "English" agree. */
internal fun langKey(code: String?): String {
    val c = code?.trim()?.lowercase(Locale.ROOT)?.replace('_', '-').orEmpty()
    if (c.isEmpty() || c == "und" || c == "unknown") return "und"
    if (c == "pob" || c == "pt-br" || c == "ptbr" || "brazil" in c) return "pt-BR"
    if (c == "zht" || c == "zh-tw" || c == "zh-hant" || c == "chinese (traditional)") return "zh-TW"
    val base = c.substringBefore('-')
    if (base.length == 2) return base
    if (base.length == 3) return threeToTwo[bibliographic[base] ?: base] ?: base
    // A name ("English"): find the language it names.
    return Locale.getISOLanguages().firstOrNull { Locale(it).getDisplayLanguage(Locale.ENGLISH).equals(c, ignoreCase = true) } ?: c
}

/** The language's English name, which is how the sources name theirs. */
internal fun englishName(key: String): String = when (key) {
    "pt-BR" -> "Portuguese (Brazil)"
    "zh-TW" -> "Chinese (Traditional)"
    else -> Locale(key.substringBefore('-')).getDisplayLanguage(Locale.ENGLISH).takeIf { it.isNotBlank() && !it.equals(key, ignoreCase = true) } ?: key.uppercase(Locale.ROOT)
}

/** Anime by its id or its genres, as the Mac tells (track-preferences.ts). */
internal fun isAnime(id: String, genres: List<String>): Boolean =
    id.startsWith("kitsu:") || id.startsWith("mal:") || genres.any { it.equals("anime", ignoreCase = true) }
