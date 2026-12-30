package app.harbor.tv

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.base.tr

/**
 * What a sign-in page is at, one question after another (the Mac's GateDesk.swift). It knows neither the page nor the
 * model: `sends` is given the answers once the last is there, and says what came of it.
 *
 * `known`: there was an account here; `last`: the one whose sign-in was ended, which is then asked only for its password.
 */
class GateDesk(known: Boolean, last: String? = null, private val sends: (GateDesk, (GateAnswer) -> Unit) -> Unit) {
    enum class Ask {
        Name, Key, Password, Again,
        /** Nothing to type: what making an account comes with, and the button for it. */
        Agree,
    }

    /** What each asks for, one thing after another. */
    enum class Form(vararg asks: Ask) {
        SignIn(Ask.Name, Ask.Password),
        Create(Ask.Name, Ask.Password, Ask.Again, Ask.Agree),
        Reset(Ask.Name, Ask.Key, Ask.Password, Ask.Again);

        val asks = asks.toList()
    }

    data class Place(val form: Form, val ask: Ask)

    /** Where the page began: what it has to say first stands there. */
    val start = if (known) Place(Form.SignIn, if (last == null) Ask.Name else Ask.Password) else Place(Form.Create, Ask.Name)
    var place by mutableStateOf(start)
        private set
    /** The places before this one, which is where back leads. */
    var trail by mutableStateOf(if (start.ask == Ask.Name) emptyList() else listOf(Place(start.form, Ask.Name)))
        private set
    val form: Form get() = place.form
    val ask: Ask get() = place.ask

    var username by mutableStateOf(last.orEmpty())
    var password by mutableStateOf("")
    var again by mutableStateOf("")
    var key by mutableStateOf("")
        private set
    var busy by mutableStateOf(false)
        private set
    /** What went wrong. */
    private var note by mutableStateOf<String?>(null)
    /** Went on without the right answer. */
    private var tried by mutableStateOf(false)
    /** Sent back to put one answer right: the ones after it stand. */
    private var mends = false

    // ------------------------------------------------------------ one thing at a time

    val canGoBack: Boolean get() = !busy && trail.isNotEmpty()

    fun turn(to: Form) {
        if (busy || to == form) return
        mends = false
        val named = ask != Ask.Name && nameIsRight
        move(Place(to, Ask.Name))
        // The name was given on the way here.
        if (to == Form.Reset && named) move(Place(to, Ask.Key))
    }

    /** On to the next thing asked for, or off with all of it after the last. */
    fun next() {
        if (busy) return
        if (!answers(ask)) { note = null; tried = true; return }
        val after = form.asks.drop(form.asks.indexOf(ask) + 1)
        val to = if (mends) after.indexOfFirst { it == Ask.Agree || !answers(it) } else after.indices.firstOrNull() ?: -1
        if (to < 0) return send()
        mends = mends && after[to] != Ask.Agree
        val form = form
        for (a in after.take(to + 1)) move(Place(form, a))
    }

    fun back() {
        if (!canGoBack) return
        mends = false
        move(trail.last())
    }

    /** Back to the name, from anywhere after it. */
    fun rename() {
        if (!canGoBack || ask == Ask.Name) return
        mends = false
        move(Place(form, Ask.Name))
    }

    /** Typing takes back what was said about it. */
    fun touched() { note = null; tried = false }

    private fun move(to: Place) {
        // A password typed for one is not the other's, but signing in and signing up share theirs.
        if ((to.form == Form.Reset) != (form == Form.Reset)) forget()
        val i = trail.indexOf(to)
        if (i >= 0) trail = trail.take(i) else if (to != place) trail = trail + place
        place = to
        touched()
    }

    private fun forget() { password = ""; again = ""; key = "" }

    /** What is wrong here. */
    val trouble: String?
        get() = note ?: when {
            !tried || answers(ask) -> null
            ask == Ask.Again && again.isNotEmpty() -> tr("Passwords don't match.")
            else -> rule(place)
        }

    // ------------------------------------------------------------ what is typed

    val name: String get() = username.trim()
    val nameIsRight: Boolean get() = NAME.matches(name)
    /** The recovery key as it is sent. */
    val keyLetters: String get() = letters(key)

    /** The key's blocks are told apart while it grows; taking a letter off leaves the rest alone. */
    fun typeKey(new: String) { key = if (new.length > key.length) blocks(new) else new }
    fun pasteKey(text: String) { key = blocks(text) }

    fun answers(a: Ask): Boolean = when (a) {
        Ask.Name -> if (form == Form.SignIn) name.isNotEmpty() else nameIsRight
        Ask.Key -> keyLetters.length == KEY_LETTERS
        Ask.Password -> if (form == Form.SignIn) password.isNotEmpty() else password.length >= 8
        Ask.Again -> again == password
        Ask.Agree -> true
    }

    // ------------------------------------------------------------ sent

    private fun send() {
        if (!form.asks.all(::answers)) return
        busy = true
        note = null
        sends(this) { answer ->
            busy = false
            when (answer) {
                is GateAnswer.Refused -> refused(answer.why, answer.about?.let(::asked))
                GateAnswer.SignedIn -> forget()
                GateAnswer.Ignored -> Unit
            }
        }
    }

    /** Said where the answer it is about was given. */
    private fun refused(why: String, about: Ask?) {
        if (about != null && about != ask && Place(form, about) in trail) { mends = true; move(Place(form, about)) }
        note = why
    }

    private fun asked(part: TypedPart): Ask = when (part) {
        TypedPart.Name -> Ask.Name
        TypedPart.Password -> Ask.Password
        TypedPart.Again -> Ask.Again
        TypedPart.Key -> Ask.Key
    }

    companion object {
        private val NAME = Regex("[a-zA-Z0-9_]{3,24}")
        private const val KEY_LETTERS = 20

        /** The rule for an answer, under its field. */
        fun rule(p: Place): String? = when (p.ask) {
            Ask.Name -> if (p.form == Form.SignIn) null else tr("3 to 24 letters, numbers, or underscores.")
            Ask.Key -> tr("The 20-character key from when you created your account.")
            Ask.Password -> if (p.form == Form.SignIn) null else tr("At least 8 characters")
            Ask.Again, Ask.Agree -> null
        }

        /** What of a key counts, however it was written. */
        fun letters(s: String) = s.uppercase(java.util.Locale.ROOT).filter { it in 'A'..'Z' || it in '0'..'9' }
        private fun blocks(s: String) = letters(s).take(KEY_LETTERS).chunked(5).joinToString("-")
    }
}

/** What came of signing in, up or anew. */
sealed interface GateAnswer {
    data object SignedIn : GateAnswer
    /** `about`: which of the answers it is, where it is one of them alone. */
    data class Refused(val why: String, val about: TypedPart? = null) : GateAnswer
    /** Nothing was asked: something else is still on its way. */
    data object Ignored : GateAnswer
}

/** Signs in, up or anew with a desk's answers. */
fun AppModel.signIn(desk: GateDesk, answer: (GateAnswer) -> Unit) = when (desk.form) {
    GateDesk.Form.SignIn -> signInHarbor(desk.name, desk.password, answer)
    GateDesk.Form.Create -> accountEdits.createAccount(desk.name, desk.password, desk.again, answer)
    GateDesk.Form.Reset -> accountEdits.recover(desk.name, desk.keyLetters, desk.password, desk.again, answer)
}
