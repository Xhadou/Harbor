package app.harbor.tv

/**
 * The account's recovery key as it is typed: four blocks of five, pasted whole or a block at a
 * time (recovery-key-input.tsx).
 */
class RecoveryKeyBlocks(val blocks: List<String> = List(COUNT) { "" }) {
    val text: String get() = blocks.joinToString("")
    val isWhole: Boolean get() = blocks.all { it.length == LENGTH }

    /**
     * Block `i` as it was typed or pasted into, tidied, what is too much for it going on into the next
     * ones; and the block to go on with, or null to stay.
     */
    fun typed(i: Int, value: String): Pair<RecoveryKeyBlocks, Int?> {
        val typed = clean(value)
        if (typed.length > LENGTH) return spread(typed, if (typed.length >= COUNT * LENGTH) 0 else i)
        val next = RecoveryKeyBlocks(blocks.mapIndexed { n, b -> if (n == i) typed else b })
        return next to if (typed.length == LENGTH) next.blocks.indices.firstOrNull { it > i && next.blocks[it].length < LENGTH } else null
    }

    fun paste(text: String): Pair<RecoveryKeyBlocks, Int> = spread(clean(text), 0)

    private fun spread(text: String, from: Int): Pair<RecoveryKeyBlocks, Int> {
        val next = RecoveryKeyBlocks(blocks.mapIndexed { n, b -> if (n < from) b else text.drop((n - from) * LENGTH).take(LENGTH) })
        return next to (next.blocks.indexOfFirst { it.length < LENGTH }.takeIf { it >= 0 } ?: (COUNT - 1))
    }

    companion object {
        const val COUNT = 4
        const val LENGTH = 5
        internal fun clean(s: String): String = s.uppercase(java.util.Locale.ROOT).filter { it in 'A'..'Z' || it in '0'..'9' }
    }
}
