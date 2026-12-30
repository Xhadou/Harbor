package app.harbor.phone.pages.settings

import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import app.harbor.core.tracking.Letterboxd
import app.harbor.core.tracking.LetterboxdChoice
import app.harbor.core.tracking.LetterboxdFailure
import app.harbor.core.tracking.TrackerCalls
import app.harbor.core.tracking.TrackerLists
import app.harbor.core.tracking.WatchlistMove
import app.harbor.core.tracking.call
import app.harbor.phone.look.Question
import app.harbor.phone.look.Says
import app.harbor.phone.pages.title.quietly
import app.harbor.tv.DeviceCode
import app.harbor.tv.Meta
import app.harbor.tv.PublicMetaDb
import app.harbor.tv.Tracker
import app.harbor.tv.Trackers
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.net.URLDecoder
import java.security.SecureRandom
import java.util.UUID

/** Where a connection by code stands. */
sealed interface CodeStep {
    data object Asking : CodeStep
    data class Waiting(val code: DeviceCode) : CodeStep
    data class Connected(val words: String) : CodeStep
    data class Stopped(val name: String, val why: String) : CodeStep
}

/** Where the watchlist's way to or from Trakt stands. */
sealed interface MoveStep {
    data object Idle : MoveStep
    data class Reading(val out: Boolean) : MoveStep
    data class Moving(val words: String) : MoveStep
    data class Done(val words: String) : MoveStep
}

/** The profile's library, which the settings pages don't hold themselves. */
class Watchlist(
    /** The saved titles as id and type; null where they couldn't be read. */
    val read: suspend () -> List<Pair<String, String>>?,
    /** Adds them, telling how far it is; how many, or null where it couldn't. */
    val add: suspend (List<Meta>, (Int, Int) -> Unit) -> Int?,
)

/** What a tracker lends the profile's picture, where the app offers that. */
class Wearing(val wears: (Tracker) -> Boolean, val wear: (Tracker, Boolean) -> Unit)

/** The tracker pages of Settings (TrackerPages.swift). One per opened profile. */
@Stable
class TrackersModel(
    val trackers: Trackers,
    private val calls: TrackerCalls,
    private val lists: TrackerLists,
    val publicMeta: PublicMetaDb,
    val letterboxd: Letterboxd,
    val profile: String,
    /** The main profile's name, where this is another one that may use its sign-ins. */
    val mainName: String?,
    private val malClientId: String,
    private val scope: CoroutineScope,
    private val readChoice: () -> LetterboxdChoice,
    private val writeChoice: (LetterboxdChoice) -> Unit,
    val watchlist: Watchlist?,
    val wearing: Wearing?,
    /** Signed out of by hand: nothing for it waits on. */
    private val cut: (Tracker) -> Unit,
    /** Something was connected or cut: lists and rows are read again. */
    private val changed: () -> Unit,
) {
    private var turn by mutableIntStateOf(0)

    /** Reading it anywhere on a page draws that page again after a change. */
    private fun seen() = turn

    fun touched() {
        turn++
        changed()
    }

    fun connected(t: Tracker): Boolean { seen(); return trackers.session(profile, t) != null }

    fun name(t: Tracker): String? { seen(); return trackers.session(profile, t)?.username }

    fun since(t: Tracker): Long? { seen(); return trackers.entries(profile)[t.key]?.takeIf { own(t.key) && it.v != null && it.t > 0 }?.t }

    fun own(key: String): Boolean { seen(); return mainName == null || trackers.source(profile, key) == "own" }

    fun use(key: String, own: Boolean) {
        trackers.setSource(profile, key, if (own) "own" else "primary")
        touched()
    }

    fun offers(t: Tracker): Boolean = t != Tracker.Mal || malClientId.isNotEmpty() || connected(t)

    fun disconnect(t: Tracker, leaving: String) = Says.ask(
        Question(tr("Disconnect"), tr(leaving), tr("Disconnect"), danger = true) {
            if (wearing?.wears?.invoke(t) == true) wearing.wear(t, false)
            trackers.disconnect(profile, t)
            cut(t)
            touched()
        },
    )

    // ------------------------------------------------------------ Trakt and Simkl, by code

    var code by mutableStateOf<CodeStep>(CodeStep.Asking)
        private set

    /** Asks for a code and waits for it to be typed in. Ends with its caller; a refusal waits to be asked again. */
    suspend fun connectByCode(t: Tracker) {
        val trakt = t == Tracker.Trakt
        val lost = if (trakt) tr("Couldn't reach Trakt") else tr("Couldn't reach Simkl")
        code = CodeStep.Asking
        val asked = quietly { trackers.deviceCode(t) }
        if (asked == null) {
            code = CodeStep.Stopped(lost, tr("Something went wrong. Try again."))
            return
        }
        code = CodeStep.Waiting(asked)
        code = when (val why = trackers.await(profile, asked)) {
            null -> {
                touched()
                val who = name(t)
                CodeStep.Connected(
                    if (who != null) tr(if (trakt) "Connected as @{username}" else "Connected as {username}", "username" to who)
                    else if (trakt) tr("Connected to Trakt") else tr("Connected to Simkl"),
                )
            }
            "The code ran out. Try again." -> CodeStep.Stopped(tr("Code expired"), tr("The authorization code timed out before you finished. Try again."))
            "Trakt was told no.", "Simkl didn't allow recording what you watch." ->
                CodeStep.Stopped(tr("Access denied"), tr("Authorization was denied. Try again if this was unintentional."))
            else -> CodeStep.Stopped(lost, tr(why))
        }
    }

    // ------------------------------------------------------------ MyAnimeList and AniList, in the browser

    var busy by mutableStateOf(false)
        private set
    var error by mutableStateOf<String?>(null)
    /** Set once a browser sign-in is in; the sheet goes down on it. */
    var signedIn by mutableStateOf<Tracker?>(null)

    private var verifier = ""
    private var state = ""

    fun beginBrowser() {
        error = null
        signedIn = null
    }

    /** MyAnimeList's page, for a new attempt. */
    fun malPage(): String {
        verifier = ByteArray(48).also { SecureRandom().nextBytes(it) }.joinToString("") { "%02x".format(it) }
        state = UUID.randomUUID().toString()
        return "https://myanimelist.net/v1/oauth2/authorize?response_type=code&client_id=$malClientId" +
            "&code_challenge=$verifier&code_challenge_method=plain&state=$state&redirect_uri=$MAL_BACK"
    }

    /** The page handed the code back by itself (harbor-mac://mal). Only this attempt's answer counts. */
    fun malCame(address: String) {
        if (state.isEmpty() || "state=$state" !in address) return
        malSend(malCode(address))
    }

    fun malSend(code: String) {
        if (busy || code.isEmpty() || verifier.isEmpty()) return
        busy = true
        error = null
        scope.launch {
            try {
                val r = calls.send.call(
                    "POST", "https://myanimelist.net/v1/oauth2/token",
                    form = listOf("client_id" to malClientId, "grant_type" to "authorization_code", "code" to code, "code_verifier" to verifier, "redirect_uri" to MAL_BACK),
                )
                val answer = r.takeIf { it.ok }?.json?.let(::words)
                val why = if (answer == null) trKey("Something went wrong. Try again.") else trackers.signedIn(profile, Tracker.Mal, answer)
                if (why != null) error = tr(why) else {
                    touched()
                    signedIn = Tracker.Mal
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                error = tr("Something went wrong. Try again.")
            } finally {
                busy = false
            }
        }
    }

    fun aniListSend(pasted: String) {
        if (busy || pasted.isBlank()) return
        busy = true
        error = null
        scope.launch {
            val why = quietly { trackers.signedIn(profile, Tracker.AniList, aniListToken(pasted)) ?: "" } ?: trKey("Something went wrong. Try again.")
            busy = false
            if (why.isNotEmpty()) error = tr(why) else {
                touched()
                signedIn = Tracker.AniList
            }
        }
    }

    // ------------------------------------------------------------ the watchlist, there and back

    var move by mutableStateOf<MoveStep>(MoveStep.Idle)
        private set
    val moving: Boolean get() = move is MoveStep.Reading || move is MoveStep.Moving

    fun export() {
        val mine = watchlist ?: return
        if (moving) return
        move = MoveStep.Reading(out = true)
        scope.launch {
            val saved = quietly { mine.read() }
            if (saved == null) {
                move = MoveStep.Done(tr("Couldn't read your watchlist. Try again."))
                return@launch
            }
            val plan = WatchlistMove(saved)
            if (plan.count == 0) {
                move = MoveStep.Done(
                    if (plan.anime > 0) tr("Nothing to send. All {n} watchlist items are anime, which Trakt can't track.", "n" to plan.anime)
                    else tr("Your watchlist is empty, nothing to send."),
                )
                return@launch
            }
            move = MoveStep.Idle
            var text = tr("Add {n} titles from your Harbor watchlist to Trakt? Trakt skips any it already has.", "n" to plan.count)
            if (plan.anime > 0) text += "\n" + tr("{n} anime titles will be left out (Trakt has no IDs for them).", "n" to plan.anime)
            Says.ask(Question(tr("Export to Trakt"), text, tr("Continue")) { send(plan) })
        }
    }

    private fun send(plan: WatchlistMove) {
        move = MoveStep.Moving(tr("Sending to Trakt…"))
        scope.launch {
            move = try {
                val sent = lists.export(plan)
                changed()
                MoveStep.Done(
                    listOfNotNull(
                        tr("Sent {n} to Trakt", "n" to sent),
                        if (plan.anime > 0) tr("skipped {n} anime", "n" to plan.anime) else null,
                        if (plan.count > sent) tr("{n} not matched", "n" to plan.count - sent) else null,
                    ).joinToString(" · "),
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                why(e)
            }
        }
    }

    fun bring() {
        val mine = watchlist ?: return
        if (moving) return
        move = MoveStep.Reading(out = false)
        scope.launch {
            val found = try {
                lists.traktWatchlist().map { it.meta }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                move = why(e)
                return@launch
            }
            if (found.isEmpty()) {
                move = MoveStep.Done(tr("Your Trakt watchlist is empty, nothing to import."))
                return@launch
            }
            move = MoveStep.Idle
            Says.ask(Question(tr("Import from Trakt"), tr("Add {n} titles from your Trakt watchlist to Harbor?", "n" to found.size), tr("Continue")) { keep(mine, found) })
        }
    }

    private fun keep(mine: Watchlist, found: List<Meta>) {
        move = MoveStep.Moving(tr("Importing {done} / {total}", "done" to 0, "total" to found.size))
        scope.launch {
            val n = quietly { mine.add(found) { done, all -> move = MoveStep.Moving(tr("Importing {done} / {total}", "done" to done, "total" to all)) } }
            if (n != null) changed()
            move = MoveStep.Done(if (n != null) tr("Added {n} to your Harbor watchlist", "n" to n) else tr("Couldn't read your watchlist. Try again."))
        }
    }

    private fun why(e: Exception): MoveStep {
        val (words, n) = WatchlistMove.words(e)
        return MoveStep.Done(tr(words, "n" to n))
    }

    // ------------------------------------------------------------ PublicMetaDB

    var keyError by mutableStateOf<String?>(null)

    fun metaName(): String? { seen(); return publicMeta.session(profile)?.username }

    fun metaConnected(): Boolean { seen(); return publicMeta.session(profile) != null }

    fun connectMeta(key: String) {
        if (busy) return
        busy = true
        keyError = null
        scope.launch {
            val good = quietly { publicMeta.connect(profile, key, null) } == true
            busy = false
            if (good) touched() else keyError = tr("Invalid API key or unable to reach PublicMetaDB")
        }
    }

    fun verifyMeta() {
        if (busy) return
        busy = true
        scope.launch {
            val good = quietly { publicMeta.verify(profile) } == true
            busy = false
            Says.say(if (good) tr("Connection verified") else tr("Connection failed"), if (good) "checkmark" else "exclamationmark.triangle")
        }
    }

    fun disconnectMeta() = Says.ask(
        Question(tr("Disconnect PublicMetaDB?"), tr("Playback scrobbling and resume point sync with PublicMetaDB will stop for this profile."), tr("Disconnect"), danger = true) {
            publicMeta.disconnect(profile)
            touched()
        },
    )

    // ------------------------------------------------------------ Letterboxd

    val choice: LetterboxdChoice get() { seen(); return readChoice() }

    fun change(how: LetterboxdChoice.() -> Unit) {
        writeChoice(readChoice().copy().apply(how))
        touched()
    }

    fun letterboxdName(): String? { seen(); return letterboxd.session(profile)?.username }

    fun letterboxdConnected(): Boolean { seen(); return letterboxd.session(profile) != null }

    /** Null when the name is taken, else why not. */
    suspend fun publicName(typed: String): String? {
        val name = typed.trim()
        val c = readChoice().copy().apply { username = name }
        return try {
            val n = letterboxd.check(c)
            change { username = name }
            Says.say(tr("Connected. {n} catalogs are available.", "n" to n), "checkmark")
            null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            tr((e as? LetterboxdFailure)?.words ?: "Something went wrong. Try again.")
        }
    }

    /** Null when the list is added, else why not. */
    suspend fun addList(address: String): String? {
        val l = quietly { letterboxd.list(address) } ?: return tr("Could not resolve that Letterboxd list URL.")
        change { add(l) }
        return null
    }

    var asksCode by mutableStateOf(false)
        private set

    fun signInLetterboxd(username: String, password: String, code: String, done: () -> Unit) {
        if (busy || username.isBlank() || password.isEmpty()) return
        busy = true
        error = null
        scope.launch {
            when (val got = quietly { letterboxd.signIn(profile, username, password, code.takeIf { asksCode }, readChoice()) }) {
                is Letterboxd.SignIn.Done -> {
                    change { enabled = true; full = true; this.username = got.username }
                    asksCode = false
                    done()
                }
                is Letterboxd.SignIn.NeedsCode -> asksCode = true
                is Letterboxd.SignIn.Failed -> error = tr(got.words)
                null -> error = tr("Something went wrong. Try again.")
            }
            busy = false
        }
    }

    fun disconnectLetterboxd() = Says.ask(
        Question(tr("Disconnect"), tr("Disconnect Letterboxd? Your diary, friends and ratings will stop showing until you reconnect."), tr("Disconnect"), danger = true) {
            letterboxd.disconnect(profile)
            touched()
        },
    )

    /** A sheet that waited here goes; what it half did is put away. */
    fun leave() {
        error = null
        keyError = null
        asksCode = false
        signedIn = null
        if (!moving) move = MoveStep.Idle
    }

    /** MyAnimeList's answer as [Trackers.signedIn] takes it, with the time it runs out. */
    private fun words(answer: JsonElement): Map<String, String>? {
        val o = answer as? JsonObject ?: return null
        val got = o.mapNotNull { (k, v) -> (v as? JsonPrimitive)?.let { k to it.content } }.toMap().toMutableMap()
        got["expires_in"]?.toLongOrNull()?.let { got["expires_at"] = (System.currentTimeMillis() / 1000 + it).toString() }
        return got
    }

    companion object {
        private const val MAL_BACK = "harbor-mac://mal"
        const val ANILIST_PAGE = "https://anilist.co/api/v2/oauth/authorize?client_id=59748&response_type=token"

        private val CODE = Regex("[?&#]code=([^&\\s#]+)")

        /** The code in what was pasted: the page's whole address, or the code alone. */
        fun malCode(pasted: String): String = CODE.find(pasted)?.let { URLDecoder.decode(it.groupValues[1], "UTF-8") }
            ?: pasted.trim().trim('"', '\'')

        /** The token in what was pasted: the page's whole address, or the token alone. */
        fun aniListToken(pasted: String, now: Long = System.currentTimeMillis()): Map<String, String> {
            val text = pasted.trim()
            if ('#' !in text) return mapOf("access_token" to text.removePrefix("access_token="))
            val got = text.substringAfter('#').split('&').mapNotNull {
                val at = it.indexOf('=')
                if (at < 0) null else it.substring(0, at) to it.substring(at + 1)
            }.toMap().toMutableMap()
            got["expires_in"]?.toLongOrNull()?.let { got["expires_at"] = (now / 1000 + it).toString() }
            return got
        }
    }
}
