package app.harbor.tv

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import com.google.zxing.qrcode.encoder.Encoder
import kotlin.math.floor
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/*
 * Long text on a TV: a key, an addon's address, a new account, a sign-in that needs a browser.
 * The TV asks; a phone answers through Harbor's service, sealed so only this TV can read it
 * (PhoneHandover.kt), and the remote can still type it where typing is possible.
 */

data class AskField(val key: String, val label: String, val secret: Boolean = false, val initial: String = "")

sealed interface Ask {
    val title: String
    val hint: String
}

/** Text to paste or type: the answer maps each field's key to what was given. */
data class TextAsk(override val title: String, override val hint: String, val fields: List<AskField>, val help: String? = null, val done: String = "Done") : Ask

/** A sign-in only a browser can do ("mal" or "anilist"): the answer carries the service's tokens. */
data class SignInAsk(override val title: String, override val hint: String, val service: String) : Ask

/** How a phone answers an [Ask]. */
interface Handover {
    /** Opens a session for [ask] on Harbor's service, or null when it can't be reached. */
    suspend fun open(ask: Ask): HandoverSession?
}

interface HandoverSession {
    /** The short code shown on the TV, as "K7QX-4MD2". */
    val code: String
    /** The address the phone opens, which the QR code carries. */
    val url: String
    /** The phone's answer, by field key; null when cancelled or expired. */
    suspend fun await(): Map<String, String>?
    suspend fun cancel()
}

/** No phone: only the remote. */
object NoHandover : Handover {
    override suspend fun open(ask: Ask): HandoverSession? = null
}

/**
 * A page that asks for [ask]: the phone's code beside the fields, which the remote can fill too
 * (a [SignInAsk] has no fields: only a phone can do it). [onAnswer] gets the first full answer.
 * After a refusal, raising [again] asks from the start. The page stays the same one meanwhile: a
 * new one in its place would take the focused row away, and the focus would go to the rail.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun AskPage(model: AppModel, ask: Ask, again: Int = 0, onAnswer: (Map<String, String>) -> Unit) {
    var session by remember(ask, again) { mutableStateOf<HandoverSession?>(null) }
    var answered by remember(ask, again) { mutableStateOf(false) }
    // Set once the service has failed to answer, not while it is still being asked.
    var unreachable by remember(ask, again) { mutableStateOf(false) }
    var attempt by remember(ask, again) { mutableStateOf(0) }
    fun answer(a: Map<String, String>) { if (!answered) { answered = true; onAnswer(a) } }
    LaunchedEffect(ask, again, attempt) {
        while (!answered) {
            val began = System.currentTimeMillis()
            val s = model.handover.open(ask)
            session = s
            if (s == null) { unreachable = true; break }
            s.await()?.let { answer(it); return@LaunchedEffect }
            // Ten minutes are up: a fresh code. One that ended early waits first, so it can't spin.
            if (System.currentTimeMillis() - began < 60_000) delay(5_000)
        }
    }
    // Leaving the page ends the session, so a late answer from the phone lands nowhere.
    DisposableEffect(ask, again) { onDispose { session?.let(::cancelLater) } }

    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(ask.hint, style = H.body.copy(color = H.dim), modifier = Modifier.padding(start = 20.dp, end = 20.dp, bottom = 8.dp))
        SoftSwap(session) { s ->
            if (s != null) Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                PhoneArea(s, phoneNote(ask))
                if (ask is TextAsk) SettingsHeading("Or type it with the remote")
            }
        }
        when (ask) {
            is TextAsk -> {
                val values = remember(ask, again) { mutableStateMapOf<String, String>().apply { ask.fields.forEach { put(it.key, it.initial) } } }
                Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    ask.fields.forEachIndexed { i, f ->
                        Field(
                            f.label, values[f.key].orEmpty(), f.secret,
                            if (i == ask.fields.lastIndex) ImeAction.Done else ImeAction.Next,
                            Modifier.settingsSpot("field:${f.key}"),
                        ) { values[f.key] = it }
                    }
                }
                val full = ask.fields.all { !values[it.key].isNullOrBlank() }
                SettingRow(ask.done, if (full) "" else "Fill in every field first", null, key = "ask-done") {
                    // A password keeps its spaces: the Mac takes it as typed, and the two must match.
                    if (full) answer(ask.fields.associate { it.key to values[it.key].orEmpty().let { v -> if (it.secret) v else v.trim() } })
                }
                ask.help?.let { SettingsNote(it) }
            }
            // Only a phone can answer, so one row keeps the focus on the page and says what's happening.
            // One row, not one per state: a focused row swapped for another loses the focus to the rail.
            is SignInAsk -> {
                val s = session
                val (title, detail, value) = when {
                    unreachable -> Triple("Try again", "This needs your phone, and Harbor's service couldn't be reached. Check the connection first.", null)
                    s == null -> Triple("Getting a code for your phone…", "", null)
                    else -> Triple("Waiting for your phone", "Scan the code, or open the address and type the code in", "Cancel")
                }
                SettingRow(title, detail, value, key = "ask-phone") {
                    when {
                        unreachable -> { unreachable = false; attempt++ }
                        s != null -> model.settingsNav.up()
                    }
                }
            }
        }
    }
}

/** What happens to the phone's answer on its way here. */
private fun phoneNote(ask: Ask) =
    if (ask is SignInAsk && ask.service == "mal") "MyAnimeList sends its sign-in through Harbor's service, which passes it to this TV and keeps nothing."
    else "It's sent to this TV only, sealed."

/** Where the phone comes in: a code to scan, or the address and the code to type there. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun PhoneArea(s: HandoverSession, note: String) {
    Row(
        Modifier.padding(horizontal = 20.dp, vertical = 6.dp),
        horizontalArrangement = Arrangement.spacedBy(24.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        QrCode(s.url, Modifier.size(150.dp))
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("Scan this with your phone, or open", style = H.body.copy(color = H.dim))
            Text(shownAddress(s.url), style = H.label)
            Text(s.code, style = H.title.copy(letterSpacing = 3.sp_()), modifier = Modifier.padding(top = 4.dp))
            Text(note, style = H.caption, modifier = Modifier.padding(top = 6.dp))
        }
    }
}

/** The address without its scheme or code: the code is shown on its own, and the page asks for it. */
private fun shownAddress(url: String) = url.substringAfter("://").substringBeforeLast('.')

/**
 * [text] as a QR code: dark modules on a light tile, the way every phone camera reads one (a
 * light-on-dark code is read by some and not others), with the quiet zone the standard asks for.
 * Each run of modules in a row is one rectangle, on whole pixels so no seams show between rows.
 */
@Composable
private fun QrCode(text: String, modifier: Modifier) {
    val runs = remember(text) { qrRuns(text) }
    Canvas(modifier) {
        val (count, rows) = runs ?: return@Canvas
        val quiet = 4
        val cell = floor(size.minDimension / (count + quiet * 2))
        val origin = (size.minDimension - cell * count) / 2
        drawRoundRect(H.light, cornerRadius = androidx.compose.ui.geometry.CornerRadius(10.dp.toPx()))
        for ((y, row) in rows.withIndex()) {
            for (run in row) {
                drawRect(
                    H.onLight,
                    topLeft = Offset(origin + run.first * cell, origin + y * cell),
                    size = Size((run.last - run.first + 1) * cell, cell),
                )
            }
        }
    }
}

/** The module count across, and each row's runs of dark modules; null if [text] can't be encoded. */
private fun qrRuns(text: String): Pair<Int, List<List<IntRange>>>? = runCatching {
    val m = Encoder.encode(text, ErrorCorrectionLevel.M).matrix
    m.width to (0 until m.height).map { y ->
        buildList {
            var x = 0
            while (x < m.width) {
                if (m.get(x, y).toInt() == 1) {
                    val start = x
                    while (x < m.width && m.get(x, y).toInt() == 1) x++
                    add(start until x)
                } else x++
            }
        }
    }
}.getOrNull()

@OptIn(kotlinx.coroutines.DelicateCoroutinesApi::class)
private fun cancelLater(s: HandoverSession) {
    kotlinx.coroutines.GlobalScope.launch(kotlinx.coroutines.Dispatchers.IO) { runCatching { s.cancel() } }
}
