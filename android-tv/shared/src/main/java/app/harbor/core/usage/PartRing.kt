package app.harbor.core.usage

/** The ring that shows what something is made of: the same colours for the same parts in every Harbor app, and where each part lies. */
object PartRing {
    /** Told apart also by eyes that see fewer colours. */
    const val FILM = 0xFF5488CA
    const val DOWNLOAD = 0xFFC66F43
    const val TRAILER = 0xFFB9A3DB
    const val LIVE = 0xFFA8465F
    const val PICTURES = 0xFF4CB091
    const val LISTS = 0xFFA85EA2
    const val TEMPORARY = 0xFFAC9F3C
    /** What is only there, and can't be cleared here. */
    const val OTHERS = 0xFF9A9A9D
    const val SETTINGS = 0xFF6A6A6E

    private const val GAP = 2.5f
    private const val LEAST = 0.012f

    class Arc(val from: Float, val sweep: Float)

    /** The arcs of [shares], in degrees from the top, with a gap between them; [turn] is how much of the way round is drawn. Null where there is none to draw. */
    fun arcs(shares: List<Float>, turn: Float = 1f): List<Arc?> {
        // The smallest is still seen.
        val weights = shares.map { s -> s.coerceAtLeast(0f).let { if (it > 0) maxOf(it, minOf(LEAST, it * 1_000)) else 0f } }
        val sum = weights.sum()
        if (sum <= 0) return shares.map { null }
        val gap = if (weights.count { it > 0 } > 1) GAP else 0f
        var at = -90f
        return weights.map { w ->
            val sweep = w / sum * 360 * turn
            (if (sweep > gap) Arc(at + gap / 2, sweep - gap) else null).also { at += sweep }
        }
    }
}
