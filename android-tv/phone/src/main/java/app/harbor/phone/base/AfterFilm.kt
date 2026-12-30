package app.harbor.phone.base

import androidx.compose.runtime.snapshotFlow
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/**
 * A link or a reminder pressed while a film is up: it would take the film's page away, so it waits until the film
 * has gone, from the tabs and from the model's history. The last one counts.
 */
class AfterFilm(scope: CoroutineScope, private val up: () -> Boolean) {
    private var next: (() -> Unit)? = null

    init { scope.launch { snapshotFlow(up).collect { if (!it) next?.let { go -> next = null; go() } } } }

    fun go(then: () -> Unit) { if (up()) next = then else { next = null; then() } }
}
