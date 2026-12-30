package app.harbor.tv

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.concurrent.ConcurrentHashMap

/**
 * What each profile left part-way at Trakt, Simkl and PublicMetaDB, by profile and service. Each is
 * asked on its own beside the row, so a slow one holds up neither the row nor the others; `news` hears
 * of a profile whose places changed. `ask` answers null where the service couldn't be asked. On the main thread.
 */
internal class PlacesElsewhere(
    private val scope: CoroutineScope,
    /** What each last said: it stands in while one can't be asked. */
    private val kept: ConcurrentHashMap<Pair<String, String>, List<TrackerPlace>>,
    /** When each was last asked; taken out, it is asked anew. */
    private val askedAt: ConcurrentHashMap<Pair<String, String>, Long>,
    private val now: () -> Long = System::currentTimeMillis,
    private val ask: suspend (profile: String, service: String) -> List<TrackerPlace>?,
    private val news: (profile: String) -> Unit,
) {
    private val asking = HashMap<Pair<String, String>, Job>()

    /** What is known of the profile's places at `services`; what is due is asked for. */
    fun of(profile: String, services: List<String>): List<TrackerPlace> {
        for (service in services) {
            val key = profile to service
            val at = askedAt[key]
            if (at != null && (asking[key]?.isActive == true || now() - at < PLACES_LAST_MS)) continue
            asking[key]?.cancel()
            askedAt[key] = now()
            asking[key] = scope.launch { read(key) }
        }
        return services.flatMap { kept[profile to it].orEmpty() }
    }

    private suspend fun read(key: Pair<String, String>) {
        var found = ask(key.first, key.second)
        // One that never answered leaves the row short, and nothing else may ask again for a long time.
        for (wait in ASK_AGAIN_MS) {
            if (found != null || kept.containsKey(key)) break
            delay(wait)
            found = ask(key.first, key.second)
        }
        if (found == null) {
            if (!kept.containsKey(key)) askedAt.remove(key)
            return
        }
        if (kept.put(key, found).orEmpty() != found) news(key.first)
    }

    internal companion object {
        /** How long an answer serves the row, which is put together after every save. */
        const val PLACES_LAST_MS = 5 * 60_000L
        val ASK_AGAIN_MS = listOf(15_000L, 60_000L, 240_000L)
    }
}
