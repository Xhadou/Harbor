package app.harbor.tv

import app.harbor.core.browse.Answer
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
 * The service has two doors: [near] whoever asks, and its own address, [base], for when that one is shut.
 */
class TitleService(
    private val fetch: Fetch = NetFetch,
    private val now: () -> Long = System::currentTimeMillis,
    private val base: String = "$HARBOR_SERVICE/titles",
    private val near: String? = "$HARBOR_TITLES/titles",
) {
    @Volatile private var restsUntil = Long.MIN_VALUE
    /** The same for the near door, once the other has answered in its place. */
    @Volatile private var nearRestsUntil = Long.MIN_VALUE
    private val nearDoor: String? get() = near?.takeIf { now() >= nearRestsUntil }

    /** Which door to ask at. */
    val door: String get() = nearDoor ?: base

    /** The service failed a moment ago: it is left alone for a while. */
    val resting: Boolean get() = now() < restsUntil

    /** Who is asked first; the other one where that fails. */
    enum class First { Harbor, Cinemeta }

    private sealed interface Heard {
        class Said(val document: JsonObject) : Heard
        data object Nothing : Heard
        data object Failed : Heard
    }

    /**
     * The document at one of Cinemeta's paths ("catalog/movie/top.json"). [cinemeta] reads the
     * same from the address it is given, and its failures are the caller's.
     */
    @Suppress("UNCHECKED_CAST")
    suspend fun <T : JsonObject?> ask(path: String, first: First = First.Harbor, cinemeta: suspend (url: String) -> T): T {
        val theirs = "${Stremio.CINEMETA}/$path"
        if (resting || !SERVED.matches(path)) return cinemeta(theirs)
        if (first == First.Cinemeta) {
            val found = try {
                Result.success(cinemeta(theirs))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Result.failure(e)
            }
            if (found.getOrNull() != null) return found.getOrThrow()
            return (hear(path) as? Heard.Said)?.document as T? ?: found.getOrThrow()
        }
        val heard = hear(path)
        if (heard is Heard.Said) return heard.document as T
        val found = cinemeta(theirs)
        // With Cinemeta silent too it is this device's connection, and says nothing of the service.
        if (heard == Heard.Failed && found != null) restsUntil = now() + REST_MS
        return found
    }

    private suspend fun hear(path: String): Heard {
        val near = nearDoor ?: return read(path, say(base, path, PATIENCE_MS))
        // Whatever comes in JSON is the service's own word, and would be the same at its other door.
        say(near, path, NEAR_PATIENCE_MS)?.takeIf { it.json is JsonObject }?.let { return read(path, it) }
        return read(path, say(base, path, PATIENCE_MS)).also { if (it != Heard.Failed) nearRestsUntil = now() + REST_MS }
    }

    private suspend fun say(door: String, path: String, patience: Long): Answer? = try {
        withTimeoutOrNull(patience) { fetch.get("$door/$path") }
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        null
    }

    private fun read(path: String, answer: Answer?): Heard {
        if (answer?.status != 200) return Heard.Failed
        val said = answer.json as? JsonObject ?: return Heard.Failed
        if (path.startsWith("meta/")) return if (said["meta"] is JsonObject) Heard.Said(said) else Heard.Nothing
        val list = said["metas"] as? JsonArray ?: return Heard.Nothing
        // Nothing on a later page is the end of the list.
        return if (list.isNotEmpty() || LATER.containsMatchIn(path)) Heard.Said(said) else Heard.Nothing
    }

    companion object {
        /** The app's one: what it learns of the service holds for everybody. */
        val shared = TitleService()

        /** For who brings a network of their own. */
        fun over(fetch: Fetch): TitleService = if (fetch === NetFetch) shared else TitleService(fetch)

        private const val PATIENCE_MS = 5_000L
        private const val NEAR_PATIENCE_MS = 3_000L
        private const val REST_MS = 10 * 60_000L

        /** What the service answers at all; the rest is Cinemeta's alone and says nothing about how it is doing. */
        private val SERVED = Regex("""catalog/(movie|series)/top(/.+)?\.json|meta/(movie|series)/tt\d+\.json""")
        private val LATER = Regex("""[/&]skip=[1-9]""")
    }
}
