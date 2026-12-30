package app.harbor.tv

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/**
 * Shows a change made in Settings at once and saves it a moment later, so a slider isn't a hundred
 * writes. `save` is given the profile it was made for, whoever is on by then.
 */
internal class SettingsDesk(private val scope: CoroutineScope, private val save: suspend (profile: String, Map<String, JsonElement?>) -> Unit) {
    private var waiting by mutableStateOf<Pair<String, Map<String, JsonElement?>>?>(null)
    /** On their way, oldest first. */
    private var sent by mutableStateOf<List<Pair<String, Map<String, JsonElement?>>>>(emptyList())
    private var timer: Job? = null
    private var saving: Job? = null

    /** `doc` with what `profile` changed since and isn't saved yet. */
    fun over(profile: String, doc: JsonObject): JsonObject =
        (sent + listOfNotNull(waiting)).filter { it.first == profile }.fold(doc) { d, c -> applied(d, c.second) }

    fun change(profile: String, changes: Map<String, JsonElement?>) {
        if (waiting != null && waiting?.first != profile) send()
        waiting = profile to waiting?.second.orEmpty() + changes
        timer?.cancel()
        timer = scope.launch { delay(PAUSE_MS); send() }
    }

    private fun send() {
        val batch = waiting ?: return
        val earlier = saving
        sent = sent + batch
        waiting = null
        saving = scope.launch {
            earlier?.join()
            try { save(batch.first, batch.second) } finally { sent = sent.filter { it !== batch } }
        }
    }

    /** Once everything changed so far is saved, or couldn't be. */
    suspend fun flush() {
        timer?.cancel()
        send()
        saving?.join()
    }

    private companion object { const val PAUSE_MS = 400L }
}
