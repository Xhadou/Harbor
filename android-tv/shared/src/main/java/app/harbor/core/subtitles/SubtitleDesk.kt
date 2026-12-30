package app.harbor.core.subtitles

import app.harbor.core.base.tr
import app.harbor.tv.langKey
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.io.File

/** What the subtitles need of the player underneath. [tracks] is the film's own and those added. */
interface SubtitleDeck {
    val tracks: List<SubtitleTrack>
    /** Of the film, in seconds; null while it isn't known. */
    val duration: Double?
    /** Null: no subtitles. */
    fun choose(number: Int?)
    /**
     * Loads a file of our own and shows it; one that is loaded already is only chosen. Its track comes to
     * [tracks] with [file] as its `externalFilename`.
     */
    fun add(file: String, title: String, lang: String)
    /** Next time this title starts in this language; "off": without. */
    fun remember(lang: String)
    fun say(words: String)
}

/** How the profile wants one picked (PlayerPrefs, TrackLangs). */
data class SubtitlePrefs(
    val textOff: Boolean = false,
    /** The film is heard in a language subtitles are wanted in. */
    val onlyForced: Boolean = false,
    /** One found late may take the place of the one that shows. */
    val betterLater: Boolean = false,
    val embeddedFirst: Boolean = false,
    val secondLanguage: String? = null,
)

/** The subtitles of one film as the player picks them and the viewer changes them (PlayerSubtitles.swift). */
class SubtitleDesk(
    val finder: SubtitleFinder,
    val deck: SubtitleDeck,
    private val memory: SubtitleMemory,
    private val scope: CoroutineScope,
    /** A folder of the app's cache, for files the viewer opens. */
    private val folder: File,
) {
    /** The other language over the film: which one, and its lines. */
    data class Second(val url: String, val lang: String, val cues: List<SubCue>)

    private val mutableSecond = MutableStateFlow<Second?>(null)
    val second: StateFlow<Second?> = mutableSecond.asStateFlow()

    var prefs = SubtitlePrefs()
        private set
    private var chosenByHand = false
    private var secondByHand = false
    private var picking = false
    private var pickedOnline: String? = null
    private var picks = 0
    private var searched = false
    private var known = false
    private var work: Job? = null

    private val film get() = finder.playing

    /** Another film. [ready] is to be called once the player knows its tracks. */
    fun begin(film: SyncFilm?, langs: List<String>, prefs: SubtitlePrefs) {
        work?.cancel()
        this.prefs = prefs
        chosenByHand = false; secondByHand = false; picking = false; pickedOnline = null; searched = false; known = false
        picks++
        mutableSecond.value = null
        finder.begin(film, langs) {
            searched = true
            pickOnline()
            pickSecondByItself()
        }
    }

    /** The film turned out to be heard in a language subtitles are wanted in: none are looked for. */
    fun onlyForced(on: Boolean) { prefs = prefs.copy(onlyForced = on) }

    /** The film's tracks are there, and the profile's own pick among them is made. */
    fun ready() {
        if (known) return
        known = true
        // A choice made while the film was still opening stands.
        if (!chosenByHand && !bringBack() && searched) pickOnline()
    }

    /** What was chosen for this film before, where it still stands. True: nothing is left to pick. */
    private fun bringBack(): Boolean {
        val f = film ?: return false
        val choice = memory.get(f.memoryKey)?.takeIf { SubtitleMemory.applies(it, f.streamKey) } ?: return false
        if (choice.flag("off")) { chosenByHand = true; deck.choose(null); return true }
        val source = choice.text("source")
        if (source == null) {
            val id = choice.text("trackId")?.toIntOrNull()
            val lang = choice.text("lang")?.let(::langKey)
            val own = deck.tracks.filter { !it.external && (lang == null || langKey(it.lang) == lang) }
            val t = own.firstOrNull { it.number == id } ?: own.firstOrNull { it.title == choice.text("title") } ?: own.firstOrNull().takeIf { lang != null }
            if (t == null) return false
            chosenByHand = true
            deck.choose(t.number)
            return true
        }
        chosenByHand = true
        val path = SubtitleMemory.file(choice)
        if (path != null) {
            if (File(path).exists()) deck.add(path, choice.text("title") ?: File(path).name, choice.text("lang") ?: "")
            else deck.say(LOST())
            return true
        }
        // Fetched again from where it was.
        val s = finder.state.value.found.firstOrNull { it.subtitle.url == source }?.subtitle ?: SubtitleMemory.online(choice) ?: return true
        val at = picks
        work = scope.launch {
            val answer = finder.fetch(s, deck.duration)
            if (at != picks) return@launch
            if (answer is SubtitleFinder.Fetched.Ready) show(answer.file, s, byHand = false) else deck.say(LOST())
        }
        return true
    }

    /**
     * The best in the languages asked for, where the viewer chose nothing and what shows leaves room for it.
     * `late`: found after one was picked, which only makes way where the viewer asked for that.
     */
    fun pickOnline(late: Boolean = false) {
        if (chosenByHand || picking || !known) return
        val now = deck.tracks.firstOrNull { it.selected }
        if (prefs.textOff || prefs.onlyForced || (now != null && late && !prefs.betterLater)) return
        if (now?.external == true && now.externalFilename != pickedOnline) return
        val langs = finder.langs
        val files = finder.state.value.files
        // Another takes the place of one picked before only where it surely fits better.
        val had = files.entries.firstOrNull { it.value == pickedOnline }?.let { e -> finder.state.value.found.firstOrNull { it.subtitle.url == e.key } }
            ?.let { finder.sureness(it.subtitle) } ?: 0
        val list = SubtitlePicking.candidates(
            finder.automatic, finder::sureness, now?.let { SubtitlePicking.Now(it.lang, it.external) }, had, langs, prefs.embeddedFirst,
        )
        if (list.isEmpty()) return
        picking = true
        val at = picks
        work = scope.launch {
            val ready = fetched(list)
            if (at != picks || chosenByHand) return@launch
            picking = false
            if (ready.isEmpty()) return@launch
            val i = SubtitlePicking.pick(ready.map { finder.cues[it.first.url].orEmpty() }, deck.duration ?: 0.0) ?: return@launch
            val (s, file) = ready[i]
            pickedOnline = file
            show(file, s, byHand = false)
        }
    }

    /** The few best, side by side; those that can't be had are left out. */
    private suspend fun fetched(list: List<OnlineSubtitle>): List<Pair<OnlineSubtitle, String>> = coroutineScope {
        val duration = deck.duration
        list.map { s -> async { s to finder.fetch(s, duration) } }.mapNotNull {
            val (s, answer) = it.await()
            (answer as? SubtitleFinder.Fetched.Ready)?.let { r -> s to r.file }
        }
    }

    // By the viewer's own hand

    /** One of the film's own or an added one; null: none. */
    fun choose(t: SubtitleTrack?) {
        chosenByHand = true
        picks++
        picking = false
        finder.dropTranslations()
        deck.choose(t?.number)
        deck.remember(t?.let { langKey(it.lang) } ?: OFF)
        val link = t?.externalFilename?.let { f -> finder.state.value.files.entries.firstOrNull { it.value == f }?.key }
        keep(t, link)
    }

    /** One found online. */
    fun use(s: OnlineSubtitle) {
        chosenByHand = true
        picks++
        picking = false
        if (s.url !in finder.state.value.translating) finder.dropTranslations()
        val of = film?.key
        val at = picks
        scope.launch {
            val answer = finder.fetch(s, deck.duration)
            if (at != picks) return@launch
            when (answer) {
                is SubtitleFinder.Fetched.Ready -> show(answer.file, s, byHand = true)
                SubtitleFinder.Fetched.Translating -> {
                    deck.say(tr("Translating… we'll add it when it's ready"))
                    finder.wait(s, deck.duration) { file -> if (film?.key == of) show(file, s, byHand = true) }
                }
                SubtitleFinder.Fetched.Limited -> deck.say(tr("Limit reached"))
                SubtitleFinder.Fetched.Failed -> deck.say(tr("Couldn't load that subtitle file. Try another."))
            }
        }
    }

    private fun show(file: String, s: OnlineSubtitle, byHand: Boolean) {
        val lang = SubLang.offered(s.lang) ?: s.lang
        deck.add(file, s.releaseName ?: s.from, lang)
        if (!byHand) return
        deck.remember(langKey(lang))
        val f = film ?: return
        memory.set(f.memoryKey, entry("lang" to lang, "title" to (s.releaseName ?: s.from), "source" to s.url, "streamKey" to f.streamKey))
    }

    private fun keep(t: SubtitleTrack?, link: String?) {
        val f = film ?: return
        if (t == null) return memory.set(f.memoryKey, mapOf("off" to JsonPrimitive(true)))
        val file = t.externalFilename?.takeIf { it.startsWith("/") }
        if (t.external && link == null && file == null) return memory.forget(f.memoryKey)
        memory.set(
            f.memoryKey,
            entry("lang" to t.lang, "title" to t.title, "source" to if (t.external) link ?: file else null,
                "trackId" to if (t.external) null else t.number.toString(), "streamKey" to if (t.external) f.streamKey else null) +
                if (t.external && link == null) mapOf("imported" to JsonPrimitive(true)) else emptyMap(),
        )
    }

    private fun entry(vararg of: Pair<String, String?>): Map<String, JsonElement> =
        of.mapNotNull { (k, v) -> v?.let { k to JsonPrimitive(it) } }.toMap()

    /** A file from the phone. */
    fun load(name: String, bytes: ByteArray) {
        chosenByHand = true
        picks++
        picking = false
        finder.dropTranslations()
        val at = picks
        scope.launch {
            val file = finder.own(name, bytes, folder)
            if (at != picks) return@launch
            if (file == null) return@launch deck.say(tr("Couldn't load that subtitle file. Try another."))
            val title = name.substringBeforeLast('.')
            deck.add(file, title, "")
            deck.say(tr("Imported and now playing"))
            val f = film ?: return@launch
            memory.set(f.memoryKey, entry("title" to title, "source" to file, "streamKey" to f.streamKey) + mapOf("imported" to JsonPrimitive(true)))
        }
    }

    // The second language

    /** One found online as the other line; null: no second line. */
    fun chooseSecond(s: OnlineSubtitle?) {
        secondByHand = true
        putSecond(s)
    }

    private fun putSecond(s: OnlineSubtitle?) {
        if (s == null) { mutableSecond.value = null; return }
        val of = film?.key
        scope.launch {
            val answer = finder.fetch(s, deck.duration)
            if (film?.key != of) return@launch
            val cues = finder.cues[s.url]
            if (answer is SubtitleFinder.Fetched.Ready && cues != null) mutableSecond.update { Second(s.url, SubtitleLine.key(s.lang), cues) }
            else deck.say(tr("Couldn't load that subtitle file. Try another."))
        }
    }

    private fun pickSecondByItself() {
        val lang = prefs.secondLanguage?.takeIf { it.isNotEmpty() }?.let(::langKey) ?: return
        if (secondByHand) return
        best(lang)?.let(::putSecond)
    }

    /** The best one of a language that can be had without asking for a translation. */
    fun best(lang: String): OnlineSubtitle? =
        finder.state.value.found.map { it.subtitle }.firstOrNull { !SubLang.isOffer(it.lang) && SubtitleLine.key(it.lang) == lang && it.forced != true }

    private fun JsonObject.text(k: String) = (get(k) as? JsonPrimitive)?.takeIf { it.isString }?.content?.takeIf { it.isNotEmpty() }
    private fun JsonObject.flag(k: String) = (get(k) as? JsonPrimitive)?.content == "true"

    private companion object {
        const val OFF = "off"
        fun LOST() = tr("The saved subtitle could not be restored. Choose a subtitle.")
    }
}
