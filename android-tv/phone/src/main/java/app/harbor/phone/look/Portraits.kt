package app.harbor.phone.look

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateMapOf
import app.harbor.core.library.LocalStore
import app.harbor.core.titles.Textless
import app.harbor.phone.base.HeroPicture
import app.harbor.phone.base.LocalCardDesk
import app.harbor.phone.base.SagaRef
import app.harbor.phone.pages.title.quietly
import app.harbor.tv.Meta
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json

/**
 * Pictures without lettering, for where a title's name stands on top of its picture and would be there twice: a poster
 * where the picture is as wide as the phone, else a backdrop. What TMDB has is kept, so the next launch shows it at
 * once. [ask] is null where it couldn't be asked. For `CardDesk.portrait` and `learn`.
 */
class Portraits(
    private val store: LocalStore,
    private val scope: CoroutineScope,
    private val keyed: () -> Boolean,
    private val ask: suspend (Meta) -> Textless?,
    /** Enough for a long while of changing pictures. */
    private val most: Int = 400,
) {
    @Serializable
    private data class Kept(val id: String, val tall: String, val wide: String)

    private val serializer = ListSerializer(Kept.serializer())
    /** The oldest first. */
    private val kept = ArrayList(store.string(KEY)?.let { runCatching { Json.decodeFromString(serializer, it) }.getOrNull() }.orEmpty())
    /** By title; empty where there is none, or none yet. */
    private val found = mutableStateMapOf<String, Textless>().apply { kept.forEach { put(it.id, Textless(it.tall, it.wide)) } }
    private val asked = HashMap<String, CompletableDeferred<Unit>>()
    /** Couldn't be asked, or had none: worth another try. */
    private val unsure = kept.filter { it.tall.isEmpty() && it.wide.isEmpty() }.mapTo(HashSet()) { it.id }
    /** Came when the usual picture stood there already. */
    private val later = HashMap<String, Textless>()
    private var saving: Job? = null

    /** Null until it is known which of the two it is: one doesn't turn into the other before anybody's eyes. */
    fun picture(t: Meta): HeroPicture? {
        found[t.id]?.tall?.takeIf { it.isNotEmpty() }?.let { return HeroPicture(it, true) }
        return if (known(t.id)) HeroPicture(wide(t), false) else null
    }

    /** The lying one; null until it is known. */
    fun wide(t: Meta): String? = if (!known(t.id)) null else found[t.id]?.wide?.takeIf { it.isNotEmpty() } ?: t.backdrop

    private fun known(id: String) = id in found || !keyed()

    /** Back when it is known, or after [limit]: then the usual picture stands. [unseen]: it isn't on screen yet. */
    suspend fun look(t: Meta, unseen: Boolean = false, limit: Duration = 3.seconds) {
        if (!keyed()) return
        val id = t.id
        if (unseen) later.remove(id)?.let { found[id] = it }
        if (id in found && id !in unsure) return
        val wait = asked[id] ?: CompletableDeferred<Unit>().also { done ->
            asked[id] = done
            scope.launch {
                val art = quietly { ask(t) }
                take(id, art)
                asked.remove(id)
                done.complete(Unit)
            }
        }
        if (withTimeoutOrNull(limit) { wait.await() } == null && id !in found) found[id] = Textless()
    }

    private fun take(id: String, art: Textless?) {
        if (art != null) { unsure.remove(id); keep(id, art) } else unsure.add(id)
        val a = art ?: Textless()
        if (id !in found) found[id] = a else if (a.tall.isNotEmpty() || a.wide.isNotEmpty()) later[id] = a
    }

    /** This address leads to nothing any more: the usual picture stands in, and TMDB is asked again another time. */
    fun gone(url: String) {
        val id = found.entries.firstOrNull { it.value.tall == url || it.value.wide == url }?.key ?: return
        val had = found[id] ?: return
        found[id] = if (had.tall == url) had.copy(tall = "") else had.copy(wide = "")
        kept.removeAll { it.id == id }
        save()
    }

    private fun keep(id: String, art: Textless) {
        kept.removeAll { it.id == id }
        kept.add(Kept(id, art.tall, art.wide))
        while (kept.size > most) kept.removeAt(0)
        save()
    }

    /** All of a second's pictures in one writing. */
    private fun save() {
        if (saving?.isActive == true) return
        saving = scope.launch {
            delay(1.seconds)
            store.set(Json.encodeToString(serializer, kept), KEY)
        }
    }

    private companion object { const val KEY = "portraits" }
}

const val SAGA = "saga"

/** A film series, pictured as a title is. */
fun SagaRef.pictured() = Meta("$SAGA:$key", SAGA, name, background = backdrop)

/** The lying picture without lettering of what is shown here, found out as it comes; null until it is known. */
@Composable
fun wideArt(title: Meta?): String? {
    val desk = LocalCardDesk.current
    LaunchedEffect(title?.id, desk) { title?.let { desk.seek(it) } }
    return title?.let(desk::wide)
}
