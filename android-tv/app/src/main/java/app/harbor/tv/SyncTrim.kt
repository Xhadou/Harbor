package app.harbor.tv

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.longOrNull

/** The service's per-document limits (src/lib/profile-sync/limits.ts, service/src/sync.ts). */
internal object SyncLimits {
    private const val KB = 1024

    /** Bytes the service accepts for the document under `key` ("<scope>:<section>"). */
    fun limit(key: String): Int = when (key.substringAfterLast(':')) {
        "settings" -> 32 * KB
        "theme" -> 8 * KB
        "playerlayout" -> 16 * KB
        else -> 96 * KB
    }

    /** What a write aims for: 5% under the limit, as the Mac does. */
    fun budget(key: String): Int = (limit(key) * 0.95).toInt()
}

/** `payload` fitted to the budget; `dropped` counts the entries and removal records given up for it. */
internal class Trimmed(val payload: JsonObject, val dropped: Int)

private fun JsonElement?.time(): Long? = (this as? JsonPrimitive)?.let { it.longOrNull ?: it.doubleOrNull?.toLong() }

private class Candidate(val store: String, val key: String, val t: Long)

private fun candidates(payload: JsonObject, field: String): List<Candidate> = payload.flatMap { (store, v) ->
    val section = (v as? JsonObject)?.get(field) as? JsonObject ?: return@flatMap emptyList()
    section.map { (key, e) -> Candidate(store, key, (if (field == "items") (e as? JsonObject)?.get("t") else e).time() ?: 0L) }
}.sortedBy { it.t }

private fun without(payload: JsonObject, field: String, drop: List<Candidate>): JsonObject {
    val byStore = drop.groupBy { it.store }
    return JsonObject(payload.mapValues { (store, v) ->
        val gone = byStore[store] ?: return@mapValues v
        val o = v.jsonObject
        JsonObject(o + (field to JsonObject((o[field] as JsonObject) - gone.map { it.key }.toSet())))
    })
}

/**
 * Drops the oldest entries of the keyed stores (`{ items, gone }`, keyed-merge.ts) until
 * `sizeOf(payload)` is within `budget`, and answers what is left; the newest are kept. Removal
 * records are given up only once no entry is left, newest kept, since they are what stops an
 * older copy elsewhere bringing a title back. Null when even that doesn't fit.
 * `sizeOf` is the real thing (sealed bytes), which is not proportional to the entry count, so
 * each round drops a bit more than the overshoot suggests and later rounds drop faster.
 */
internal fun trimToBudget(payload: JsonObject, budget: Int, sizeOf: (JsonObject) -> Int): Trimmed? {
    var cur = payload
    var size = sizeOf(cur)
    var dropped = 0
    if (size <= budget) return Trimmed(cur, 0)
    for (field in listOf("items", "gone")) {
        var round = 0
        while (true) {
            val all = candidates(cur, field)
            if (all.isEmpty()) break
            val over = (size - budget).toDouble() / size
            var n = kotlin.math.ceil(all.size * (over + 0.05)).toInt()
            if (round++ >= 4) n = maxOf(n, all.size / 2)
            n = n.coerceIn(1, all.size)
            cur = without(cur, field, all.take(n))
            dropped += n
            size = sizeOf(cur)
            if (size <= budget) return Trimmed(cur, dropped)
        }
    }
    return null
}
