package app.harbor.tv

import app.harbor.core.browse.Fetch
import app.harbor.core.browse.NetFetch
import app.harbor.core.browse.get
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject

/**
 * Titles, lists and details for the questions Harbor asks by itself: from Harbor's own service, which
 * speaks Cinemeta's format, and from Cinemeta where that has none. The rows of an installed Cinemeta
 * don't come through here: those are the addon's.
 */
class TitleService(
    private val fetch: Fetch = NetFetch,
    private val now: () -> Long = System::currentTimeMillis,
    private val base: String = "$HARBOR_SERVICE/titles",
) {
    @Volatile private var restsUntil = Long.MIN_VALUE

    /** The service didn't answer a moment ago: it is left alone for a while. */
    val resting: Boolean get() = now() < restsUntil

    /**
     * The document at one of Cinemeta's paths ("catalog/movie/top.json"). [cinemeta] reads the
     * same from the address it is given, and its failures are the caller's.
     */
    suspend fun <T : JsonObject?> ask(path: String, cinemeta: suspend (url: String) -> T): T {
        @Suppress("UNCHECKED_CAST")
        return own(path) as T? ?: cinemeta("${Stremio.CINEMETA}/$path")
    }

    /** What the service has; null where Cinemeta is to be asked. */
    private suspend fun own(path: String): JsonObject? {
        if (resting || !SERVED.matches(path)) return null
        val answer = try {
            withTimeoutOrNull(PATIENCE_MS) { fetch.get("$base/$path") }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }
        if (answer?.status != 200) {
            restsUntil = now() + REST_MS
            return null
        }
        val said = answer.json as? JsonObject ?: return null
        if (path.startsWith("meta/")) return said.takeIf { it["meta"] is JsonObject }
        val list = said["metas"] as? JsonArray ?: return null
        // Nothing on a later page is the end of the list.
        return said.takeIf { list.isNotEmpty() || LATER.containsMatchIn(path) }
    }

    companion object {
        /** The app's one: what it learns of the service holds for everybody. */
        val shared = TitleService()

        /** For who brings a network of their own. */
        fun over(fetch: Fetch): TitleService = if (fetch === NetFetch) shared else TitleService(fetch)

        private const val PATIENCE_MS = 5_000L
        private const val REST_MS = 10 * 60_000L

        /** What the service answers at all; the rest is Cinemeta's alone and says nothing about how it is doing. */
        private val SERVED = Regex("""catalog/(movie|series)/top(/.+)?\.json|meta/(movie|series)/tt\d+\.json""")
        private val LATER = Regex("""[/&]skip=[1-9]""")
    }
}
