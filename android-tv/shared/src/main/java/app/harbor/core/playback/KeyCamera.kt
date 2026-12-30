package app.harbor.core.playback

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import java.io.Closeable
import java.io.IOException
import kotlin.coroutines.CoroutineContext
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Makes a small picture of a key picture's data. */
interface KeyDecoding : Closeable {
    /** [dark]: nothing to be seen, as a film goes through black between two scenes. */
    class Picture(val jpeg: ByteArray, val dark: Boolean)

    /** [first]: somebody waits for this one. Throws where it can't be had. */
    suspend fun picture(data: ByteArray, first: Boolean): Picture
}

/**
 * The timeline's pictures straight from the film's file: its index says where the key pictures lie, each is one
 * short read, several at a time, and the device's own decoder does the rest. So the whole film is covered within
 * seconds. A file without such an index, or one the device can't decode, goes to [otherwise].
 */
class KeyCamera(
    private val limits: Limits = Limits(),
    /** What it says of itself: reasons, never an address. */
    private val log: (String) -> Unit = {},
    work: CoroutineContext = Dispatchers.Default,
    private val reach: () -> FilmBytes?,
    private val decoder: (FilmIndex) -> KeyDecoding,
    private val otherwise: () -> FilmCamera?,
) : FilmCamera {
    /** Pictures over the whole film, how close at most in seconds, what they may cost in bytes, and reads at a time. */
    data class Limits(val most: Int = 240, val apart: Double = 10.0, val budget: Long = 120L shl 20, val together: Int = 5)

    internal class State {
        var index: FilmIndex? = null
        var decoder: KeyDecoding? = null
        var file: FilmBytes? = null
        var began = false
        var over = false
        /** The other way of taking them, once this one is no use. */
        var other: FilmCamera? = null
        val known = HashSet<Int>()
        val had = HashSet<Int>()
        val going = HashSet<Int>()
        var asked: Double? = null
        var near: List<Double> = emptyList()
        var along: ArrayDeque<Int> = ArrayDeque()
        var pointed = false
        var duration: Double? = null
        var workers = 0
        /** The length [along] was laid out for. */
        var laid: Double? = null
        val running: Int get() = going.size
        var good = 0
        var bad = 0
        var spent = 0L
        var sizes: List<Int> = emptyList()
        var slow = false
        /** The network failed so often in a row; for a while after, nothing unasked is tried. */
        var fails = 0
        var rests = false
        val jobs = HashMap<Int, Job>()
    }

    private val lock = Any()
    private val state = State()
    private val done = Channel<FilmPicture>(Channel.UNLIMITED)
    private val scope = CoroutineScope(work + SupervisorJob())
    override val taken: Flow<FilmPicture> = done.receiveAsFlow()

    override suspend fun prepare() = begin()

    // ---- Opening

    private fun begin() {
        synchronized(lock) { if (state.began || state.over) return; state.began = true }
        scope.launch {
            val file = reach() ?: return@launch turn("no way to read it")
            if (!synchronized(lock) { if (!state.over) state.file = file; !state.over }) { (file as? Closeable)?.close(); return@launch }
            for (trial in 0..2) {
                try {
                    val index = FilmIndex.read(file)
                    val made = decoder(index)
                    if (!synchronized(lock) { if (!state.over) { state.index = index; state.decoder = made }; !state.over }) made.close()
                    return@launch pump()
                } catch (e: Throwable) {
                    currentCoroutineContext().ensureActive()
                    // The network may be back in a moment; the file won't be another.
                    if (trial < 2 && passing(e)) { delay(1_000L + trial * 2_000); continue }
                    return@launch turn(why(e))
                }
            }
        }
    }

    /** From here on the other camera takes them. */
    private suspend fun turn(why: String) {
        log("key pictures: $why")
        val camera = otherwise() ?: return
        if (!synchronized(lock) { (!state.over && state.other == null).also { if (it) state.other = camera } }) return camera.stop()
        val freed = synchronized(lock) { listOf(state.decoder, state.file as? Closeable).also { state.decoder = null; state.file = null } }
        freed.forEach { it?.close() }
        camera.know(synchronized(lock) { state.known.toSet() })
        if (!camera.open()) return
        camera.prepare()
        val (at, was) = synchronized(lock) { state.asked to listOf(state.near, state.pointed, state.duration, state.workers) }
        if (at != null) camera.picture(at)
        @Suppress("UNCHECKED_CAST")
        camera.prefetch(was[0] as List<Double>, was[1] as Boolean, was[2] as Double?, max(0, was[3] as Int - 1))
        camera.taken.collect { done.trySend(it) }
    }

    override fun stop() {
        val (file, decoder, other) = synchronized(lock) {
            if (state.over) return
            state.over = true
            Triple(state.file, state.decoder, state.other).also { state.file = null; state.decoder = null; state.jobs.clear() }
        }
        scope.cancel()
        decoder?.close()
        (file as? Closeable)?.close()
        other?.stop()
        done.close()
    }

    // ---- What is wanted

    override fun know(places: Set<Int>) { synchronized(lock) { state.known += places; state.other }?.know(places) }

    override fun place(seconds: Double): Double {
        val (index, other) = synchronized(lock) { state.index to state.other }
        if (other != null) return other.place(seconds)
        return index?.let { i -> i.nearest(seconds)?.let { i.keys[it].seconds } } ?: seconds
    }

    override suspend fun picture(at: Double) {
        begin()
        val other = synchronized(lock) { state.asked = at; state.other }
        if (other != null) other.picture(at) else pump()
    }

    override suspend fun prefetch(places: List<Double>, pointed: Boolean, duration: Double?, helpers: Int) {
        if (places.isNotEmpty()) begin()
        val stopped = ArrayList<Job>()
        val other = synchronized(lock) {
            state.near = places; state.pointed = pointed; state.duration = duration
            state.workers = if (places.isEmpty()) 0 else min(limits.together, helpers + 1)
            if (places.isEmpty()) {
                state.asked = null
                stopped += state.jobs.values
                // Those broken off are wanted again later.
                if (stopped.isNotEmpty()) state.laid = null
            }
            state.other
        }
        stopped.forEach { it.cancel() }
        if (other != null) other.prefetch(places, pointed, duration, helpers) else pump()
    }

    private class Work(val i: Int, val first: Boolean, val index: FilmIndex, val decoder: KeyDecoding, val file: FilmBytes)

    private fun pump() {
        while (true) {
            val job = synchronized(lock) {
                val file = state.file ?: return
                val was = state.asked
                val i = next(state, limits) ?: return
                val index = state.index ?: return
                val work = Work(i, was != null && index.nearest(was) == i, index, state.decoder ?: return, file)
                state.going += i
                scope.launch(start = CoroutineStart.LAZY) { take(work) }.also { j ->
                    state.jobs[i] = j
                    j.invokeOnCompletion { synchronized(lock) { if (state.jobs[i] === j) { state.jobs -= i; state.going -= i } } }
                }
            }
            job.start()
        }
    }

    // ---- Taking one

    private suspend fun take(w: Work) {
        var picture: ByteArray? = null
        var fault: Throwable? = null
        try { picture = lit(w) } catch (e: Throwable) { fault = e }
        currentCoroutineContext().ensureActive()
        val passes = fault != null && passing(fault)
        var useless = false
        var wait = 0L
        synchronized(lock) {
            state.going -= w.i; state.jobs -= w.i
            if (picture != null) { state.good++; state.had += w.i; state.slow = false; state.fails = 0 } else if (!passes) { state.bad++; state.had += w.i }
            // The host has had enough of so many at a time.
            if (fault is FilmReach.Refused && fault.status in listOf(403, 429, 503, 509)) state.slow = true
            if (passes) state.laid = null
            if (passes && !state.rests) { state.rests = true; wait = min(60, 2L shl min(state.fails++, 5)) * 1_000 }
            useless = state.good == 0 && state.bad >= 3 && state.other == null
        }
        if (useless) { scope.launch { turn("not to be decoded: ${fault?.let(::why)}") }; return }
        if (synchronized(lock) { state.other != null }) return
        if (picture != null || !passes) done.trySend(FilmPicture(w.index.keys[w.i].seconds, picture))
        if (wait > 0) { delay(wait); synchronized(lock) { state.rests = false } }
        pump()
    }

    /** The picture there, or one just beside it where the film is black for a moment. */
    private suspend fun lit(w: Work): ByteArray {
        var first: ByteArray? = null
        val keys = w.index.keys
        // What was read counts, whatever came of it.
        val file = FilmBytes { from, count -> w.file.read(from, count).also { synchronized(lock) { state.spent += it.size } } }
        for (at in listOf(w.i, w.i + 1, w.i - 1, w.i + 2)) {
            if (at !in keys.indices || abs(keys[at].seconds - keys[w.i].seconds) >= 15) continue
            try {
                val data = w.index.picture(at, file, synchronized(lock) { guess(state.sizes, w.index.width) })
                synchronized(lock) { state.sizes = state.sizes.takeLast(23) + data.size }
                val p = w.decoder.picture(data, w.first)
                if (!p.dark) return p.jpeg
                first = first ?: p.jpeg
            } catch (e: Exception) { currentCoroutineContext().ensureActive(); if (first == null) throw e }
        }
        return first!!
    }

    internal companion object {
        fun bucket(s: Double): Int = (s / 2).roundToInt()

        private fun passing(e: Throwable) = e is IOException
        private fun why(e: Throwable) = if (e is FilmIndex.Failure) e.message.orEmpty() else e.javaClass.simpleName

        /** How much to read at once: most of the last ones would have been in it. */
        fun guess(sizes: List<Int>, width: Int): Int {
            if (sizes.size < 3) return if (width > 2000) 640 shl 10 else 256 shl 10
            return (sizes.sorted()[sizes.size * 4 / 5] * 5L / 4).coerceIn(64L shl 10, 8L shl 20).toInt()
        }

        /** The next key picture to read. */
        fun next(s: State, limits: Limits): Int? {
            val index = s.index ?: return null
            if (s.decoder == null || s.over || s.other != null) return null
            fun free(i: Int) = i !in s.had && i !in s.going && bucket(index.keys[i].seconds) !in s.known
            // Two more than there else are, so that it never waits for those nobody asked for.
            s.asked?.let { at ->
                if (s.running >= limits.together + 2) return@let
                s.asked = null
                index.nearest(at)?.takeIf(::free)?.let { return it }
            }
            if (s.rests || s.running >= if (s.slow) min(1, s.workers) else s.workers) return null
            s.duration?.let { d ->
                if (s.laid == d) return@let
                s.laid = d
                s.along = ArrayDeque(PicturePlaces.spread(d, limits.most, limits.apart).mapNotNull(index::nearest).distinct())
            }
            fun near() = s.near.firstNotNullOfOrNull { at -> index.nearest(at)?.takeIf(::free) }
            fun along(): Int? {
                while (true) {
                    val i = s.along.removeFirstOrNull() ?: return null
                    if (free(i)) return if (s.spent < limits.budget) i else null
                }
            }
            // Near the finger first; with nobody there, a few along the whole film go before the ones ahead of it.
            return if (s.pointed || s.good >= 48) near() ?: along() else along() ?: near()
        }
    }
}
