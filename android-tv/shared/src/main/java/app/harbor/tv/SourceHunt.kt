package app.harbor.tv

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.mapNotNull

/*
 * The addons answer one by one, and one that is down can take half a minute to say so. What has
 * come is listed meanwhile, and a source that starts by itself doesn't wait for the rest.
 */

/** What the addons have said so far: their sources ranked as one list, and the names of those still asked. */
class FoundStreams(val list: List<Stream> = emptyList(), val waiting: List<String> = emptyList()) {
    val done: Boolean get() = waiting.isEmpty()
}

/** How long ago the first source that plays came. */
internal enum class Since { None, Fresh, Settled, Late }

/** How long the best source so far waits for a better one (the phone's AutoSettle.least). */
internal const val SETTLE_MS = 1_500L
/** How long the addon of last time is waited for once there are others (the phone's lockedGrace). */
internal const val LAST_ADDON_MS = 10_000L

/** The search has come to something: this source starts, or with none the list is the viewer's. */
internal class Verdict(val pick: Stream?)

/**
 * Whether to go on now, null while it is worth waiting. [last]: the source or release of last time, which
 * starts the moment it is there. [from]: the addon it came from, which is waited for a while. [best]: what
 * starts where that is gone; without it the list comes up.
 */
internal fun verdict(found: FoundStreams, since: Since, from: String?, last: (FoundStreams) -> Stream?, best: ((List<Stream>) -> Stream?)?): Verdict? {
    last(found)?.let { return Verdict(it) }
    if (found.done) return Verdict(best?.invoke(found.list))
    if (from != null && from in found.waiting && since != Since.Late) return null
    if (best == null) return Verdict(null)
    return if (since >= Since.Settled) best(found.list)?.let(::Verdict) else null
}

/** Follows the search until [verdict] has one. */
@OptIn(ExperimentalCoroutinesApi::class)
internal suspend fun Flow<FoundStreams>.firstToStart(from: String?, last: (FoundStreams) -> Stream?, best: ((List<Stream>) -> Stream?)?): Stream? {
    val since = map { f -> f.list.any { it.playable } }.distinctUntilChanged().flatMapLatest { any ->
        flow {
            if (!any) return@flow emit(Since.None)
            emit(Since.Fresh)
            delay(SETTLE_MS)
            emit(Since.Settled)
            delay(LAST_ADDON_MS - SETTLE_MS)
            emit(Since.Late)
        }
    }
    return combine(this, since) { f, s -> verdict(f, s, from, last, best) }.mapNotNull { it }.first().pick
}

/**
 * What the player goes on to the next episode with: the same release, else the best of the same addon once
 * that has answered.
 */
internal fun sameSource(found: FoundStreams, addon: String?, bingeGroup: String?): Stream? =
    found.list.firstOrNull { it.playable && bingeGroup != null && it.bingeGroup == bingeGroup }
        ?: found.list.takeIf { addon !in found.waiting }?.firstOrNull { it.playable && it.addon == addon }

/** A key for each source that stays its own as others come in around it; two alike are numbered. */
fun streamKeys(streams: List<Stream>): List<String> {
    val seen = HashMap<String, Int>()
    return streams.map { s ->
        val key = listOf(s.addon, s.url ?: s.infoHash, s.name, s.detail).joinToString("|")
        val n = seen.merge(key, 1, Int::plus)!!
        if (n == 1) key else "$key#$n"
    }
}
