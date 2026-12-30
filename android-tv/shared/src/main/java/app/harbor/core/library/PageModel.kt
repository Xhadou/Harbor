package app.harbor.core.library

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

/** A page's model: what it shows is `state`, and its work runs in the page's scope. */
abstract class PageModel<S>(protected val scope: CoroutineScope, initial: S) {
    /** For what the page asks on the model's behalf. */
    val pageScope: CoroutineScope get() = scope

    private val flow = MutableStateFlow(initial)
    val state: StateFlow<S> = flow.asStateFlow()
    protected val now: S get() = flow.value
    protected fun set(change: S.() -> S) = flow.update { it.change() }

    /** Null where it couldn't be had. */
    protected suspend fun <T> attempt(ask: suspend () -> T): T? = try {
        ask()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }
}
