package app.harbor.core.streams

/** A viewer's own filter over the sources: every part that is set has to hold. */
data class CustomStreamFilter(
    val id: String,
    val name: String,
    val resolution: List<String>? = null,
    val source: List<String>? = null,
    val codec: List<String>? = null,
    val audio: List<String>? = null,
    val requireHdr: Boolean? = null,
    val cachedOnly: Boolean? = null,
    val minSeeders: Double? = null,
    val maxSizeGb: Double? = null,
) {
    companion object
}

object CustomStreamFilters {
    private fun positive(v: Double?): Double? = v?.takeIf { it > 0 }

    fun isEmpty(f: CustomStreamFilter): Boolean =
        f.resolution.isNullOrEmpty() && f.source.isNullOrEmpty() && f.codec.isNullOrEmpty() && f.audio.isNullOrEmpty() &&
            f.requireHdr != true && f.cachedOnly != true && positive(f.minSeeders) == null && positive(f.maxSizeGb) == null

    fun matches(s: ParsedStream, f: CustomStreamFilter): Boolean {
        fun allows(wanted: List<String>?, value: String) = wanted.isNullOrEmpty() || value in wanted
        if (!allows(f.resolution, s.resolution.text) || !allows(f.source, s.source.text)) return false
        if (!allows(f.codec, s.codec.text) || !allows(f.audio, s.audio.codec.text)) return false
        if (f.requireHdr == true && s.hdrFormat == null) return false
        if (f.cachedOnly == true && !s.isCachedAnywhere && !s.inLibrary.containsValue(true)) return false
        positive(f.minSeeders)?.let { if (s.seeders == null || s.seeders < it) return false }
        positive(f.maxSizeGb)?.let { if (s.size != null && s.size > it * 1_073_741_824) return false }
        return true
    }

    private fun summarize(values: List<String>?): String? =
        if (values.isNullOrEmpty()) null else if (values.size == 1) values[0] else "${values[0]} +${values.size - 1}"

    fun summary(f: CustomStreamFilter): String {
        if (isEmpty(f)) return "Any"
        val parts = listOf(f.resolution, f.source, f.codec, f.audio).mapNotNull(::summarize).filter { it.isNotEmpty() }.toMutableList()
        if (f.requireHdr == true) parts += "HDR"
        if (f.cachedOnly == true) parts += "Cached"
        positive(f.minSeeders)?.let { parts += "${JS.string(it)}+ seeds" }
        positive(f.maxSizeGb)?.let { parts += "<= ${JS.string(it)} GB" }
        return parts.joinToString(" / ")
    }
}
