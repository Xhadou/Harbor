package app.harbor.phone.base

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import app.harbor.tv.TvAsk
import app.harbor.tv.TvAsks
import app.harbor.tv.TvCode
import app.harbor.tv.TvLook
import app.harbor.tv.TvSent
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Where the app is, as far as a TV waiting to be set up goes. `Busy`: signing in isn't through (its keys, the first pull);
 * `Child`, `Barred`: a profile is open that can't, the second because the account is the primary's to manage.
 */
enum class TvPlace { SignedOut, Busy, Who, In, Child, Barred }

/** What the sheet about one TV is at. */
enum class TvStep { Looking, Asking, Sending, Done, Ended, Foreign, Unreachable, Refused }

/** The sheet about one TV. */
class TvSheet(val code: TvCode) {
    var at by mutableStateOf(TvStep.Looking)
        internal set
    var tv by mutableStateOf<TvAsk?>(null)
        internal set
}

/**
 * Setting up a TV: the scanner, the question about it, and a code that has to wait for somebody to be in. Nothing goes
 * to a TV but by [send]. In memory alone: a waiting code is gone with the app.
 */
class TvDesk(
    private val scope: CoroutineScope, private val asks: TvAsks, private val place: () -> TvPlace,
    /** False once Harbor has refused this phone's own session. */
    private val signedIn: () -> Boolean,
    /** Opens what a TV asks for besides in the browser. */
    private val page: (String) -> Unit,
    /** Says that the profile that is open can't, and why. */
    private val refuse: (TvPlace) -> Unit,
    /** Closes what is open, for a link that comes into the middle of it. */
    private val aside: () -> Unit,
    private val now: () -> Long,
) {
    /** `signs`: for whoever signs in now, and then asked at once; otherwise a profile has to be open. */
    private class Waiting(val code: TvCode, val tv: TvAsk?, val signs: Boolean, val until: Long)

    private var waiting by mutableStateOf<Waiting?>(null)
    /** A TV is set up as soon as somebody has signed in. */
    val waitsForSignIn: Boolean get() = waiting?.signs == true

    var scanning by mutableStateOf(false)
        private set
    /** A code was read and its TV is being asked for. */
    var looking by mutableStateOf(false)
        private set
    /** What was read last isn't from a Harbor TV. */
    var wrong by mutableStateOf(false)
        private set
    var sheet by mutableStateOf<TvSheet?>(null)
        private set

    private var look: Job? = null
    private var hush: Job? = null
    /** Read already, and no TV's: the service isn't asked again for every picture of it. */
    private var foreign: TvCode? = null

    init {
        scope.launch { snapshotFlow { waiting to place() }.collect { (w, at) -> if (w != null) turn(w, at) } }
        scope.launch {
            snapshotFlow { waiting }.collect { w ->
                if (w != null) scope.launch {
                    // In short steps: a sleeping phone doesn't count a long one.
                    while (waiting === w && now() < w.until) delay(5_000)
                    if (waiting === w) waiting = null
                }
            }
        }
    }

    private fun turn(w: Waiting, at: TvPlace) {
        when {
            now() >= w.until -> waiting = null
            // Told before the page has changed.
            at == TvPlace.SignedOut || !signedIn() -> if (!w.signs) waiting = Waiting(w.code, w.tv, true, w.until)
            at == TvPlace.Busy || at == TvPlace.Who && !w.signs -> {}
            (at == TvPlace.Child || at == TvPlace.Barred) && !w.signs -> { waiting = null; refuse(at) }
            else -> { waiting = null; aside(); begin(w.code, w.tv) }
        }
    }

    /** A link from outside: asked about once somebody is in. */
    fun came(link: String) {
        val code = TvCode.of(link) ?: return
        if (sheet?.at == TvStep.Sending) return
        stopScan()
        close()
        waiting = Waiting(code, null, false, now() + WAIT_MS)
    }

    // ------------------------------------------------------------ the scanner

    fun scan() {
        if (sheet?.at == TvStep.Sending) return
        close()
        waiting = null; foreign = null
        scanning = true
    }

    fun stopScan() {
        look?.cancel(); hush?.cancel()
        scanning = false; looking = false; wrong = false
    }

    /** What the camera read, picture after picture. A TV's code is taken once. */
    fun scanned(text: String) {
        if (!scanning || looking) return
        val code = TvCode.of(text)
        if (code == null || code == foreign) return isWrong()
        looking = true; wrong = false
        look = scope.launch {
            when (val found = asks.look(code)) {
                TvLook.Foreign -> { looking = false; foreign = code; isWrong() }
                else -> { stopScanned(); found(TvSheet(code), found) }
            }
        }
    }

    /** As [stopScan], from within the look itself. */
    private fun stopScanned() { look = null; stopScan() }

    private fun isWrong() {
        wrong = true
        hush?.cancel()
        hush = scope.launch { delay(2_500); wrong = false }
    }

    // ------------------------------------------------------------ the sheet

    private fun begin(code: TvCode, tv: TvAsk?) {
        val s = TvSheet(code)
        sheet = s
        if (tv != null) found(s, TvLook.Ready(tv)) else look(s)
    }

    private fun look(s: TvSheet) {
        s.at = TvStep.Looking
        look = scope.launch { val f = asks.look(s.code); if (sheet === s) found(s, f) }
    }

    private fun found(s: TvSheet, look: TvLook) {
        if (look is TvLook.Page) { sheet = null; return page(look.url) }
        if (look is TvLook.Ready) {
            if (place() == TvPlace.SignedOut) {
                sheet = null
                waiting = Waiting(s.code, look.tv, true, now() + WAIT_MS)
                return
            }
            s.tv = look.tv
        }
        s.at = when (look) {
            is TvLook.Ready -> if (look.tv.ended) TvStep.Ended else TvStep.Asking
            TvLook.Foreign -> TvStep.Foreign
            TvLook.Ended -> TvStep.Ended
            TvLook.Unreachable -> TvStep.Unreachable
            else -> TvStep.Refused
        }
        sheet = s
    }

    /** "Set up" was pressed. */
    fun send() {
        val s = sheet ?: return
        val tv = s.tv ?: return
        if (s.at != TvStep.Asking && s.at != TvStep.Unreachable) return
        s.at = TvStep.Sending
        scope.launch {
            val sent = tv.send()
            // Harbor has signed this phone out meanwhile: the TV waits for whoever signs in again.
            if (sent == TvSent.Refused && !signedIn()) {
                if (sheet === s) sheet = null
                tv.giveUp()
                waiting = Waiting(s.code, tv, true, now() + WAIT_MS)
                return@launch
            }
            s.at = when (sent) {
                TvSent.Done -> TvStep.Done
                TvSent.Ended -> TvStep.Ended
                TvSent.Unreachable -> TvStep.Unreachable
                TvSent.Refused -> TvStep.Refused
            }
        }
    }

    /** "Try again": what didn't get through, looking or sending. */
    fun again() {
        val s = sheet ?: return
        if (s.at == TvStep.Unreachable) if (s.tv != null) send() else look(s)
    }

    /** Put away. What is on its way to a TV can't be. */
    fun close() {
        val s = sheet ?: return
        if (s.at == TvStep.Sending) return
        look?.cancel()
        sheet = null
        s.tv?.let { scope.launch { it.giveUp() } }
    }

    private companion object { const val WAIT_MS = 10 * 60_000L }
}
