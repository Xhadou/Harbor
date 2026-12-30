package app.harbor.core.base

import app.harbor.tv.Parser
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.asExecutor
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import okhttp3.Call
import okhttp3.Response

/* Answers are read here, away from the thread the screen is drawn on. */

/** Below this many letters reading takes less time than going to another thread and back. */
private const val SHORT = 8_192

/** Throws where it is no JSON. */
suspend fun readJson(text: String): JsonElement =
    if (text.length < SHORT) Parser.parseToJsonElement(text) else withContext(Dispatchers.Default) { Parser.parseToJsonElement(text) }

/** Whether a body is worth reading as JSON ahead of being asked for it; pages of a website come by the same way. */
internal fun looksLikeJson(body: String): Boolean = body.firstOrNull { !it.isWhitespace() }.let { it == '{' || it == '[' }

/** The call's answer, read on a thread of the network's. The call ends when whoever waits for it is gone. */
internal suspend fun <T> Call.reading(read: (Response) -> T): T = suspendCancellableCoroutine { waiting ->
    waiting.invokeOnCancellation { cancel() }
    // Not `enqueue`, which lets only five through to one server at a time.
    Dispatchers.IO.asExecutor().execute { waiting.resumeWith(runCatching { execute().use(read) }) }
}
