package app.harbor.tv

/**
 * What a stream's name and description say about it, pulled out for the sources list: its
 * resolution, picture and sound, codec, size, seeders, and whether a debrid service already
 * holds it ("[RD+]", "[TB+]": the plus means cached, so it starts at once).
 */
data class StreamTags(
    val resolution: String,
    val badges: List<String>,
    val size: String?,
    val seeders: Int?,
    val instant: Boolean,
)

private val SIZE = Regex("""(\d+(?:[.,]\d+)?)\s?(GB|MB|GiB|MiB)\b""", RegexOption.IGNORE_CASE)
private val SEEDERS = Regex("""(?:👤|seeders?:?|💺)\s*(\d+)""", RegexOption.IGNORE_CASE)
private val CACHED = Regex("""\[(?:RD|TB|AD|PM|DL|ED|OC|PK)\+]|⚡""", RegexOption.IGNORE_CASE)

fun streamTags(name: String, detail: String): StreamTags {
    val all = "$name $detail"
    val t = all.lowercase()
    fun has(vararg k: String) = k.any { it in t }
    fun word(w: String) = Regex("""(?<![a-z0-9])$w(?![a-z0-9])""").containsMatchIn(t)
    val resolution = when {
        has("2160", "4k", "uhd") -> "4K"
        has("1440") -> "1440p"
        has("1080") -> "1080p"
        has("720") -> "720p"
        has("480") || word("sd") -> "SD"
        else -> "—"
    }
    val badges = buildList {
        when {
            has("dolby vision", "dovi") || word("dv") -> add("Dolby Vision")
            has("hdr10+") -> add("HDR10+")
            has("hdr") -> add("HDR")
        }
        when {
            has("atmos") -> add("Atmos")
            has("truehd") -> add("TrueHD")
            has("dts-hd", "dts:x") -> add("DTS-HD")
            has("ddp", "eac3", "e-ac3", "dd+") -> add("DD+")
        }
        when {
            has("av1") -> add("AV1")
            has("x265", "hevc", "h265", "h.265") -> add("HEVC")
        }
        if (has("remux")) add("Remux")
    }
    val size = SIZE.findAll(all).lastOrNull()?.let { "${it.groupValues[1].replace(',', '.')} ${it.groupValues[2].uppercase().replace("I", "i")}" }
    val seeders = SEEDERS.find(all)?.groupValues?.get(1)?.toIntOrNull()
    return StreamTags(resolution, badges, size, seeders, CACHED.containsMatchIn(all))
}

/** The addon's own label without its cache mark and resolution: "[TB+] Torrentio 1080p" → "Torrentio". */
fun streamSource(name: String): String =
    name.replace(CACHED, "").replace(Regex("""\b(2160p|1080p|720p|480p|4k|uhd|hdr|sd)\b""", RegexOption.IGNORE_CASE), "")
        .replace(Regex("""\s+"""), " ").trim().ifEmpty { name }
