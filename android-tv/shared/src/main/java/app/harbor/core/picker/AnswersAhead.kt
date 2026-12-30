package app.harbor.core.picker

import app.harbor.core.streams.array
import app.harbor.core.streams.at
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.serialization.json.JsonElement

/**
 * Addons asked for a video before Play is pressed (prefetch-request.ts). What they said waits a minute and a half
 * for the search that asks the same; one still on its way is waited for rather than asked again. The asking goes on
 * in `scope` when whoever began it has gone.
 */
class AnswersAhead(
    private val scope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Default),
    private val keeps: Long = 90_000,
    private val now: () -> Long = System::currentTimeMillis,
) {
    /** `until`: when a finished answer is good no more; null while it is on its way. */
    private class Asked(val work: Deferred<JsonElement?>, var until: Long? = null)

    private val asked = HashMap<String, Asked>()

    internal fun begin(key: String, keeps: Long? = null, load: suspend () -> JsonElement): Unit = synchronized(asked) {
        val time = now()
        asked.values.removeAll { a -> a.until?.let { it <= time } == true }
        if (key in asked) return
        val one = Asked(scope.async {
            try { load() } catch (e: CancellationException) { throw e } catch (_: Exception) { null }
        })
        asked[key] = one
        one.work.invokeOnCompletion { failed ->
            // An addon that found nothing, or failed, is asked again by whoever needs it.
            @OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
            val any = failed == null && !one.work.getCompleted().at("streams").array.isNullOrEmpty()
            synchronized(asked) { if (any) one.until = now() + (keeps ?: this.keeps) else if (asked[key] === one) asked.remove(key) }
        }
    }

    /** The answer, for the one who asks now: the next to ask has the addon asked anew. */
    internal suspend fun take(key: String): JsonElement? {
        val a = synchronized(asked) { asked.remove(key) } ?: return null
        if (a.until?.let { it <= now() } == true) return null
        return try {
            a.work.await()
        } catch (_: CancellationException) {
            currentCoroutineContext().ensureActive()
            null
        }
    }
}
