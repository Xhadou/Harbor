package app.harbor.phone.player

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/**
 * A source on its way to the player. Its link can take a minute, and the question whether to go on or to start over
 * stands over the wait: where the film begins is looked up once the link is there.
 */
class Opening(private val scope: CoroutineScope, private val hand: (OpenedFilm, Long) -> Unit, private val failed: (Exception) -> Unit) {
    /** Where it is to begin; a try that shows nothing leaves that as the place. */
    var from = 0L
    private var work: Job? = null

    fun begin(at: Long, link: suspend () -> OpenedFilm) {
        from = at
        work?.cancel()
        work = scope.launch {
            try {
                val film = link()
                hand(film, from)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                failed(e)
            }
        }
    }

    fun stop() { work?.cancel(); work = null }
}
