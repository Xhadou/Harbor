package app.harbor.phone.pages.settings

import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import app.harbor.core.browse.StreamingService
import app.harbor.tv.PhoneSettings
import app.harbor.tv.Region
import app.harbor.tv.Tracker
import app.harbor.tv.settingsLanguages
import app.harbor.tv.titleLanguages
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.util.Locale

/** A page inside Settings. */
sealed interface Stop {
    /** One of the catalogue's pages, or one that stands for itself. */
    data class Page(val id: String) : Stop
    data class Profile(val id: String) : Stop
    /** One of a long list, and languages in their order, by the row's id. */
    data class Pick(val row: String) : Stop
    data class Order(val row: String) : Stop
    data object HomeLanguages : Stop
    data object Adult : Stop
    data class Key(val field: String) : Stop
    data class Guide(val field: String) : Stop
    data object Credits : Stop
    data class Licence(val file: String) : Stop
    /** Another part's own page inside one of the above. */
    class Own(val content: @androidx.compose.runtime.Composable () -> Unit) : Stop {
        private val id = made++
        override val key get() = "Own $id"
        private companion object { var made = 0 }
    }

    /** What its scroll and fields are kept under: while one page slides out for another of its kind, both are there. */
    val key: String get() = toString()
}

/** What the catalogue asks of the app. */
interface SettingsFacts {
    val language: String get() = "en"
    val hasTmdb: Boolean get() = true
    val isMain: Boolean get() = true
    val sharesStremio: Boolean get() = false
    val hasStremioLogin: Boolean get() = true
    /** An installed addon answers for titles itself. */
    val hasMetaAddon: Boolean get() = false
    fun connected(t: Tracker): Boolean = false
    val publicMetaConnected: Boolean get() = false
    val letterboxdConnected: Boolean get() = false
    fun offers(t: Tracker): Boolean = true
    /** The interface speaks it at once, before the change is saved. */
    fun speak(code: String) {}
    /** Asks whether everything else is to take a country's languages too. */
    fun offerLanguages(languages: Region.Languages, native: String) {}
}

class Option(val value: JsonElement, val label: String, val plain: Boolean = false)

class PickOption(val value: String, val label: String, val mark: String? = null)

sealed interface Control {
    class Toggle(val get: () -> Boolean, val set: (Boolean) -> Unit) : Control
    class Menu(val options: () -> List<Option>, val get: () -> JsonElement, val set: (JsonElement) -> Unit, val segments: Boolean = false) : Control
    /** One of a few, each with what it means. */
    class Check(val on: () -> Boolean, val select: () -> Unit) : Control
    class Slide(val range: ClosedFloatingPointRange<Double>, val step: Double, val percent: Boolean, val get: () -> Double, val set: (Double) -> Unit) : Control
    class Colour(val get: () -> String, val set: (String) -> Unit) : Control
    class Typed(val hint: String, val get: () -> String, val set: (String) -> Unit) : Control
    class Pick(val options: () -> List<PickOption>, val get: () -> String, val set: (String) -> Unit) : Control
    class Order(val original: Boolean, val get: () -> List<String>, val set: (List<String>) -> Unit) : Control
    class Lead(val to: Stop) : Control
    class Action(val danger: Boolean, val go: () -> Unit) : Control
    data object Key : Control
    data object Adult : Control
    /** Drawn by a page of its own; only search finds it here. */
    data object Place : Control
}

class Row(
    /** The settings field, or a name of the row's own. */
    val id: String,
    val label: String,
    val control: Control,
    val desc: String? = null,
    val shown: () -> Boolean = { true },
    /** Said in [desc]'s place: what the row stands at. Shown as it is. */
    val says: (() -> String?)? = null,
    /** Seen but not to be changed: another setting has to go first. */
    val rests: () -> Boolean = { false },
)

class Section(
    val rows: List<Row> = emptyList(),
    val title: String? = null,
    val subtitle: String? = null,
    val shown: () -> Boolean = { true },
    /** What search finds instead of the rows, where the rows are choices or drawn apart. */
    val places: List<Row>? = null,
    val preview: Boolean = false,
)

class CatalogPage(val id: String, val label: String, val symbol: String, val sections: List<Section>)

/** A key and where it is asked for. */
class KeyRow(val field: String, val label: String, val desc: String, val placeholder: String, val page: Pair<String, String>? = null)

private fun json(v: Any?): JsonElement = when (v) {
    null -> JsonNull
    is JsonElement -> v
    is Boolean -> JsonPrimitive(v)
    is Number -> JsonPrimitive(v)
    else -> JsonPrimitive(v.toString())
}

private fun JsonElement?.text(): String? = (this as? JsonPrimitive)?.takeIf { it.isString }?.content

/** The phone's Settings (SettingsList.swift): the Mac's rows, on pages of their own. What isn't here does nothing on a phone. */
class SettingsCatalog(private val s: PhoneSettings, private val f: SettingsFacts) {
    private val hasTmdb = { f.hasTmdb }

    private fun toggle(x: PhoneSettings.Setting<Boolean>, label: String, desc: String? = null, id: String = x.toString(), shown: () -> Boolean = { true }, rests: () -> Boolean = { false }, says: (() -> String?)? = null) =
        Row(id, label, Control.Toggle({ x.value }, x::set), desc, shown, says, rests)

    /** Seen but not to be changed while [locked], with the reason in its explanation's place. */
    private fun locked(x: PhoneSettings.Setting<Boolean>, label: String, desc: String?, why: String, locked: () -> Boolean) =
        toggle(x, label, desc, rests = locked, says = { if (locked()) tr(why) else null })

    private fun menu(x: PhoneSettings.Choice, label: String, desc: String? = null, options: List<Pair<String, String>>, segments: Boolean = false, shown: () -> Boolean = { true }): Row {
        val list = options.map { Option(json(it.first), it.second) }
        return Row(x.key, label, Control.Menu({ list }, { json(x.value) }, { x.set(it.text().orEmpty()) }, segments), desc, shown)
    }

    private fun picks(x: PhoneSettings.Pick, label: String, options: List<Option>, desc: String? = null, shown: () -> Boolean = { true }) =
        Row(x.key, label, Control.Menu({ options }, { json(x.value) }, { x.set((it as JsonPrimitive).content.toInt()) }), desc, shown)

    private fun seconds(n: Int) = Option(json(n), if (n == 1) tr("1 second") else tr("{n} seconds", "n" to n), plain = true)

    private fun step(x: PhoneSettings.Pick, label: String) =
        Row(x.key, label, Control.Menu({ x.options.map(::seconds) }, { json(x.value) }, { x.set((it as JsonPrimitive).content.toInt()) }))

    private fun point(x: PhoneSettings.Point, label: String) = Row(x.key, label, Control.Menu(
        { x.options.map { if (it == null) Option(JsonNull, trKey("Automatic")) else Option(json(it), "$it%", plain = true) } },
        { json(x.value) }, { x.set((it as? JsonPrimitive)?.content?.toIntOrNull()) },
    ))

    private fun slide(x: PhoneSettings.Slide, label: String, percent: Boolean = false, shown: () -> Boolean = { true }) =
        Row(x.key, label, Control.Slide(x.range, x.step, percent, { x.value }, x::set), shown = shown)

    private fun colour(x: PhoneSettings.Text, label: String, shown: () -> Boolean = { true }) = Row(x.key, label, Control.Colour({ x.value }, x::set), shown = shown)

    private fun checks(x: PhoneSettings.Choice, search: String, all: List<Triple<String, String, String>>, title: String? = null) = Section(
        all.map { (value, label, desc) -> Row("${x.key}=$value", label, Control.Check({ x.value == value }) { if (x.value != value) x.set(value) }, desc) },
        title, places = listOf(Row(x.key, search, Control.Place)),
    )

    private fun lead(page: String, label: String, shown: () -> Boolean = { true }, says: (() -> String?)? = null) =
        Row("go.$page", label, Control.Lead(Stop.Page(page)), shown = shown, says = says)

    fun languageName(l: String): String = if (l == "Original") tr("Original") else languageLabel(l, f.language)

    private fun order(x: PhoneSettings.Order, label: String, shown: () -> Boolean = { true }) =
        Row(x.key, label, Control.Order(x.original, { x.value }, x::set), shown = shown, says = {
            val list = x.value
            if (list.isEmpty()) tr("Not set") else list.joinToString(", ", transform = ::languageName)
        })

    private fun places(vararg words: String) = Section(places = words.map { Row("#$it", it, Control.Place) })
    private fun own(id: String, label: String, symbol: String, vararg words: String) = CatalogPage(id, label, symbol, if (words.isEmpty()) emptyList() else listOf(places(*words)))

    private fun keys(rows: List<KeyRow>, title: String? = null, subtitle: String? = null) =
        Section(rows.map { Row(it.field, it.label, Control.Key, it.desc.ifEmpty { null }) }, title, subtitle)

    // ------------------------------------------------------------ sources

    private val sources = CatalogPage("sources", trKey("Sources"), "square.stack", listOf(
        keys(debridKeys, trKey("Debrid services")),
        checks(s.streamFilterLevel, trKey("Stream safety filter"), listOf(
            Triple("strict", trKey("Strict"), trKey("Hide suspicious files, mismatched releases, likely camera recordings and trailers. Also check file sizes and season packs.")),
            Triple("balanced", trKey("Balanced"), trKey("Keep the suspicious-file and release checks, but allow more results, including larger files and season packs.")),
            Triple("off", trKey("Off"), trKey("Show all results returned by addons, including releases that do not match or may be suspicious.")),
        ), trKey("Stream safety filter")),
        checks(s.streamSort, trKey("Result order"), listOf(
            Triple("harbor", trKey("Loaf ranking"), trKey("Loaf parses and scores every source and surfaces the best quality first.")),
            Triple("addon", trKey("Addon order"), trKey("Show each addon's results in the order it returned them, grouped by your addon list, as Stremio does.")),
        ), trKey("Result order")),
        Section(listOf(order(s.preferredLanguages, trKey("Stream ranking")), toggle(s.requirePreferredLanguage, trKey("Only show streams in my languages"))),
            trKey("Languages"), trKey("Sources in these languages sort to the top of the picker.")),
    ))

    private val metadata = CatalogPage("metadata", trKey("Metadata providers"), "key", listOf(
        keys(metadataKeys, subtitle = trKey("A free TMDB key adds more catalogs and artwork. Loaf also works without any key.")),
    ))

    // ------------------------------------------------------------ watching

    private val playback = CatalogPage("playback", trKey("Playback"), "play.rectangle", listOf(
        Section(listOf(Row("instantPlay", trKey("When you press Play"), Control.Menu(
            { listOf(Option(json(true), trKey("Instant")), Option(json(false), trKey("Pick a source"))) },
            { json(s.instantPlay.value) }, { s.instantPlay.set((it as JsonPrimitive).content == "true") }, segments = true,
        ), trKey("Instant starts the best-ranked stream straight away. Pick a source opens the stream list every time, so you choose the release, quality and provider yourself.")))),
        Section(listOf(
            toggle(s.resumePlayback, trKey("Resume where you left off")),
            toggle(s.resumePrompt, trKey("Ask to resume or start over"), shown = { s.resumePlayback.value }),
            toggle(s.rememberLastStream, trKey("Remember last stream")),
            toggle(s.seasonSourceLock, trKey("Stay on one source for a season")),
        )),
        Section(listOf(
            picks(s.nextEpisodeLeadSec, trKey("Next episode prompt"), listOf(
                -1 to trKey("Auto"), 0 to trKey("Off"), 30 to trKey("30s"), 45 to trKey("45s"), 60 to trKey("1 min"), 90 to trKey("1.5 min"), 120 to trKey("2 min"),
            ).map { Option(json(it.first), it.second) }),
            toggle(s.autoPlayNextEpisode, trKey("Auto-play next episode")),
            toggle(s.stillWatching, trKey("Ask if you're still watching"), shown = { s.autoPlayNextEpisode.value }),
            picks(s.stillWatchingAfter, trKey("Still watching check-in"), listOf(2 to trKey("After 2"), 3 to trKey("After 3"), 4 to trKey("After 4"), 5 to trKey("After 5")).map { Option(json(it.first), it.second) },
                shown = { s.autoPlayNextEpisode.value && s.stillWatching.value }),
            toggle(s.keepSourceNextEpisode, trKey("Keep same source on next episode")),
        ), trKey("Up next")),
        Section(listOf(
            toggle(s.showSkipButton, trKey("Show the Skip button")),
            picks(s.skipButtonHideSec, trKey("Auto-hide the Skip button after"), listOf(0 to trKey("Off"), 5 to trKey("5s"), 10 to trKey("10s"), 15 to trKey("15s"), 30 to trKey("30s")).map { Option(json(it.first), it.second) },
                shown = { s.showSkipButton.value }),
            toggle(s.autoSkipIntro, trKey("Auto-skip intros")), toggle(s.autoSkipRecap, trKey("Auto-skip recaps")), toggle(s.autoSkipOutro, trKey("Auto-skip credit outros")),
        ), trKey("Skip intros & credits")),
        keys(skipKeys),
        Section(listOf(step(s.seekBackStepSec, trKey("Back")), step(s.seekForwardStepSec, trKey("Forward"))), trKey("Seek step")),
        Section(listOf(toggle(s.seekPreviewEnabled, trKey("Show pictures over the timeline"), trKey("The film where your finger is. On mobile data they are only loaded while you move along it.")))),
        Section(listOf(
            menu(s.audioProfile, trKey("Sound profile"), options = listOf("off" to trKey("Flat"), "bass" to trKey("Bass boost"), "voice" to trKey("Vocal clarity"), "bass-reduce" to trKey("Less bass"), "night" to trKey("Night mode"))),
            toggle(s.audioNormalize, trKey("Normalize loudness"), trKey("Evens out quiet dialogue and loud action scenes with a dynamic normalizer.")),
        ), trKey("Audio")),
        Section(listOf(toggle(s.showQualityInfo, trKey("Show stream quality under the title"), trKey("See the resolution, HDR format and audio while you watch."))), trKey("Picture")),
    ))

    // ------------------------------------------------------------ subtitles

    private val twice = { s.secondarySubLang.value.isNotEmpty() }

    private val subtitles = CatalogPage("subtitles", trKey("Subtitles"), "captions.bubble", listOf(
        Section(listOf(order(s.preferredSubLangs, trKey("Subtitle languages")), toggle(s.subtitlesOffByDefault, trKey("Start with subtitles off")))),
        Section(listOf(lead("subtitles.look", trKey("Subtitle style")), lead("subtitles.sources", trKey("Subtitle sources")))),
        Section(listOf(
            toggle(s.preferEmbeddedSubs, trKey("Prefer embedded subtitles"), trKey("Keep the subtitle track included in the video file instead of switching to a downloaded one.")),
            toggle(s.subtitleAutoUpgrade, trKey("Upgrade subtitles when better ones load"), trKey("Switch to a better language match if it arrives after playback starts. Leave off to keep the current track.")),
            toggle(s.forcedSubsWhenNativeAudio, trKey("Forced subs with native audio")),
            toggle(s.subHideSdh, trKey("Hide sound effects and speaker names")),
            toggle(s.subShowInPip, trKey("Show subtitles in Picture-in-Picture")),
        ), trKey("Choosing a track")),
        Section(listOf(
            Row("secondarySubLang", trKey("Second subtitle language"), Control.Pick(
                { listOf(PickOption("", tr("Off"))) + settingsLanguages.map { PickOption(it, languageName(it), Flags.language(it)) } },
                { s.secondarySubLang.value }, s.secondarySubLang::set,
            )),
            menu(s.subSecondaryPlacement, trKey("Where it shows"), options = listOf("top" to trKey("Top of the screen"), "bottom" to trKey("Above the main line")), shown = twice),
            slide(s.subSecondaryScale, trKey("Second line size"), percent = true, shown = twice),
        ), trKey("Dual subtitles"), trKey("Show two subtitle languages at once. Useful for learning a language or watching together.")),
    ))

    private fun provider(id: String, label: String, desc: String? = null) = toggle(s.subtitleSource(id), label, desc)

    private val subtitleSources = CatalogPage("subtitles.sources", trKey("Subtitle sources"), "", listOf(
        Section(listOf(
            provider("opensubtitles", "OpenSubtitles"), provider("wyzie", "Wyzie", trKey("A fast community subtitle index. Off by default; turn it on for extra coverage on newer or niche releases.")),
            provider("addons", trKey("Subtitle addons"), trKey("Any subtitle addons you have installed are searched here too.")),
        )),
        Section(listOf(provider("subdl", "SUBDL"), provider("subsource", "Subsource")), trKey("Needs an API key")),
        keys(subtitleKeys),
    ))

    private fun look(v: String) = { s.subStyle.value == v }

    private val assSays = mapOf(
        "no" to trKey("Styled (ASS) subs keep their own font, color, and size. Truest to the release, but the size can vary a lot between files."),
        "scale" to trKey("Auto-adjusts styled (ASS) subtitles so dialogue stays the same size across files, while keeping their colors, fonts, and sign placement."),
        "font" to trKey("Keeps the file's colors, size, and sign placement, but swaps in your font."),
        "force" to trKey("Force your size, font, and color onto styled subs so every file looks consistent. Best for Arabic or subs showing boxes."),
    )

    private val subtitleLook = CatalogPage("subtitles.look", trKey("Subtitle style"), "", listOf(
        Section(preview = true, places = listOf(Row("look#preview", trKey("Preview"), Control.Place))),
        Section(listOf(
            slide(s.subFontSize, trKey("Subtitle font size")),
            toggle(s.subBold, trKey("Bold text")),
            menu(s.subAlignX, trKey("Alignment"), options = listOf("left" to trKey("Left"), "center" to trKey("Center"), "right" to trKey("Right"))),
            slide(s.subMarginY, trKey("Distance from bottom")),
            toggle(s.subLiftAboveControls, trKey("Move subtitles above player controls")),
        )),
        Section(listOf(
            menu(s.subStyle, trKey("Background"), options = listOf("shadow" to trKey("Drop shadow"), "outline" to trKey("Outline"), "box" to trKey("Black bar"))),
            slide(s.subBoxOpacity, trKey("Background opacity"), percent = true, shown = look("box")),
            colour(s.subBoxColor, trKey("Box color"), look("box")),
            slide(s.subBorderSize, trKey("Outline thickness"), shown = look("outline")),
            colour(s.subFontColor, trKey("Text color")), colour(s.subBorderColor, trKey("Outline color")),
            slide(s.subOpacity, trKey("Opacity"), percent = true),
        )),
        Section(listOf(Row("subAssOverride", trKey("Styled (ASS) subtitles"), Control.Menu(
            { listOf("no" to trKey("Keep the file's look"), "scale" to trKey("Match my size"), "font" to trKey("Change font only"), "force" to trKey("Use my style")).map { Option(json(it.first), it.second) } },
            { json(s.subAssOverride.value) }, { s.subAssOverride.set(it.text().orEmpty()) },
        ), says = { assSays[s.subAssOverride.value]?.let { tr(it) } }))),
        Section(listOf(Row("look#reset", trKey("Reset subtitle style to defaults"), Control.Action(false, s::resetSubtitleLook)))),
    ))

    // ------------------------------------------------------------ languages

    private val languages = CatalogPage("languages", trKey("Languages"), "globe", listOf(
        Section(listOf(
            Row("uiLanguage", trKey("Display language"), Control.Pick(
                { Words.languages.map { PickOption(it.code, it.nativeLabel) } }, { f.language }, { f.speak(it); s.uiLanguage.set(it) },
            )),
            Row("region", trKey("Where you watch from"), Control.Pick(
                { Region.all.map { PickOption(it, Region.name(it, f.language), Flags.region(it)) } }, { s.region.value }, ::watchFrom,
            ), shown = hasTmdb),
        )),
        Section(listOf(
            Row("tmdbLanguage", trKey("Language"), Control.Menu({
                // A country's own form ("de-AT") is offered where the region set it.
                val now = s.tmdbLanguage.value
                val own = if (now.isEmpty() || titleLanguages.any { it.first == now }) emptyList()
                else listOf(Option(json(now), Locale.forLanguageTag(now).getDisplayName(Locale.forLanguageTag(f.language)), plain = true))
                listOf(Option(json(""), trKey("English (default)"))) + own + titleLanguages.map { Option(json(it.first), it.second, plain = true) }
            }, { json(s.tmdbLanguage.value) }, { s.tmdbLanguage.set(it.text().orEmpty()) })),
            toggle(s.translateTitles, trKey("Translate titles"), trKey("Show translated names in the language selected above. Turn off to keep original titles.")),
            toggle(s.translateDescriptions, trKey("Translate overviews"), trKey("Translate plot descriptions and taglines into the language above. Turn off to keep English overviews."),
                shown = { s.tmdbLanguage.value.isNotEmpty() }),
        ), trKey("Titles and descriptions"), trKey("The language TMDB serves show and film text in. Separate from the interface language above."), shown = hasTmdb),
        Section(listOf(menu(s.animeTitleLanguage, trKey("Anime Title Language"), options = listOf("english" to trKey("English"), "romaji" to trKey("Romaji"), "native" to trKey("Native/Japanese"))))),
        Section(listOf(order(s.preferredAudioLangs, trKey("Audio languages"))), subtitle = trKey("When a release ships multiple audio tracks, Loaf selects the first match from this list.")),
        Section(listOf(order(s.tmdbImageLangs, trKey("Artwork"))),
            subtitle = trKey("Posters, logos, and title art load in the first available language from this list. \"Original\" uses the title's own language. Needs a TMDB key."), shown = hasTmdb),
    ))

    private fun watchFrom(code: String) {
        if (code == s.region.value) return
        s.region.set(code)
        val l = Region.languages(code) ?: return
        if (l.app == f.language) return
        f.offerLanguages(l, Words.languages.firstOrNull { it.code == l.app }?.nativeLabel ?: return)
    }

    // ------------------------------------------------------------ home

    private val home = CatalogPage("home", trKey("Home"), "house.fill", listOf(
        Section(listOf(
            Row("heroFeed", trKey("Featured source"), Control.Menu({
                // Trakt answers only someone signed in there.
                listOf("trending" to trKey("Trending"), "trakt" to "Trakt", "simkl" to "Simkl", "classic" to trKey("Classic"))
                    .filter { it.first != "trakt" || s.heroFeed.value == "trakt" || f.connected(Tracker.Trakt) }.map { Option(json(it.first), it.second) }
            }, { json(s.heroFeed.value) }, { s.heroFeed.set(it.text().orEmpty()) })),
            toggle(s.hideWatchedInHero, trKey("Hide watched titles in the featured hero")),
        ), trKey("Home hero"), shown = { s.homeMode.value != "classic" }),
        Section(listOf(
            lead("home.rows", trKey("Rows")), lead("home.continue", trKey("Continue Watching")), lead("home.services", trKey("Streaming catalogs"), shown = hasTmdb),
            Row("homeLanguages", trKey("Home catalogs"), Control.Lead(Stop.HomeLanguages), shown = hasTmdb, says = { s.homeLanguages.value.size.let { if (it == 0) tr("All") else "$it" } }),
            toggle(s.homeNewEpisodes, trKey("New Episodes row")),
            toggle(s.homeShowAllAddonRows, trKey("Show every addon row"), trKey("By default, addon rails that duplicate the built-in ones (Trending, Popular, Top Rated, etc.) are merged so you don't see the same row twice. Turn this on to show every one, duplicates and all.")),
        )),
        Section(listOf(
            toggle(s.showWatchedBadge, trKey("Watched badge")),
            toggle(s.hideWatchedInCatalogs, trKey("Hide watched titles in catalogs")), toggle(s.hideUnreleased, trKey("Hide unreleased titles")),
        ), trKey("Titles")),
        checks(s.homeMode, trKey("Home style"), listOf(
            Triple("harbor", trKey("Loaf curated"), trKey("The big picture, Top 10, trending titles and a row for each service. Your addons' lists come below, without repeats.")),
            Triple("classic", trKey("Classic Stremio"), trKey("Continue Watching, then your installed addons. Every catalog renders as its own row, install order, no dedup, no hero.")),
        ), trKey("Home style")),
    ))

    private val homeRows = CatalogPage("home.rows", trKey("Rows"), "", listOf(places(trKey("Hide row"))))

    private val homeServices = CatalogPage("home.services", trKey("Streaming catalogs"), "", listOf(
        Section(
            StreamingService.all.map { x ->
                val stored = { s.raw("streaming") as? JsonObject }
                Row("streaming.${x.key}", x.name, Control.Toggle({ x.isOn(stored()) }) { s.change(mapOf("streaming" to x.turned(stored()))) })
            },
            subtitle = trKey("Top titles per service. Toggle off the ones you don't pay for."), places = listOf(Row("streaming", trKey("Streaming catalogs"), Control.Place)),
        ),
    ))

    private fun source(name: String, label: String, desc: String?, why: String): Row {
        val x = s.continueSource(name)
        val locked = { s.continueSourceLocked(name) }
        return toggle(x, label, desc, rests = locked, says = { if (locked()) tr(why) else null })
    }

    private val aloneWords = trKey("Unavailable while Continue Watching is kept private to each profile.")

    private val homeContinue = CatalogPage("home.continue", trKey("Continue Watching"), "", listOf(
        Section(listOf(
            toggle(s.cwAdvanceNext, trKey("Advance Continue Watching to the next episode")),
            toggle(s.cwHideCaughtUp, trKey("Remove shows once you're caught up")),
            menu(s.animeCwEnd, trKey("When the latest episode ends"), options = listOf("hide" to trKey("Hide"), "timer" to trKey("Timer")), segments = true),
            toggle(s.cwPlayUnreleased, trKey("Allow playing unreleased episodes")),
            toggle(s.animeOnlyInAnimeRoom, trKey("Keep anime in the Anime room only")),
            toggle(s.cwPerProfile, trKey("Keep Continue Watching private to each profile"),
                trKey("Only show Continue Watching for the profile that's active. Each profile sees just its own progress, so what you watch stays hidden from the other profiles that share this account.")),
        ), trKey("Continue Watching")),
        Section(listOf(
            source("library", trKey("Loaf library"), null, aloneWords),
            toggle(s.continueSource("local"), trKey("Downloads")),
            source("trakt", trKey("Trakt progress"), null, trKey("Unavailable while Continue Watching is kept private to each profile, because Trakt progress is shared across every profile on this account.")),
            source("simkl", trKey("Simkl progress"), null, trKey("Unavailable while Continue Watching is kept private to each profile, because Simkl progress is shared across every profile on this account.")),
            source("publicmetadb", trKey("PublicMetaDB progress"), null, aloneWords),
            locked(s.cwClearProviderProgress, trKey("Also clear provider playback progress"),
                trKey("When you dismiss a Continue Watching card, also delete its saved playback position from every connected provider. Watch history, ratings, and watchlist statuses are unchanged."), aloneWords) { s.cwPerProfile.value },
        ), trKey("Continue Watching sources"), trKey("Choose which services feed your Continue Watching row. Turn on as many as you like and Loaf merges them, keeping the most recent progress for each title. What you watch is still scrobbled to every connected service regardless of what you pick here.")),
        Section(listOf(toggle(s.cwPreferEpisodeStill, trKey("Prefer episode still artwork")))),
    ))

    // ------------------------------------------------------------ title pages

    private val spoils = { s.hideSpoilers.value }

    private val titles = CatalogPage("titles", trKey("Title pages"), "loaf.titles", listOf(
        Section(listOf(lead("titles.scores", trKey("Scores")))),
        Section(listOf(
            toggle(s.hideSpoilers, trKey("Blur spoilers")),
            toggle(s.spoilerHideThumbnails, trKey("Blur thumbnails"), shown = spoils), toggle(s.spoilerHideTitles, trKey("Blur titles"), shown = spoils),
            toggle(s.spoilerHideDescriptions, trKey("Blur descriptions"), shown = spoils), toggle(s.blurEpisodes, trKey("Blur episode images on detail page"), shown = spoils),
            toggle(s.spoilerSkipNext, trKey("Keep the next episode visible"), shown = spoils),
        ), trKey("Spoilers")),
        Section(listOf(
            toggle(s.showEpisodeRating, trKey("Show IMDb rating on episodes")), toggle(s.showEpisodeDescription, trKey("Show episode description")),
            toggle(s.hdEpisodeImages, trKey("High-quality episode images")), toggle(s.episodeArcGroups, trKey("Group episodes by story arc"), shown = hasTmdb),
        ), trKey("Episodes")),
        Section(listOf(toggle(s.showTraktComments, trKey("Show comments on detail pages")), toggle(s.blurComments, trKey("Blur comments and reviews by default"))), trKey("Comments")),
        Section(listOf(toggle(s.showAnilistComments, trKey("Show AniList comments")), toggle(s.anilistBlurComments, trKey("Blur comments by default"), shown = { s.showAnilistComments.value }))),
    ))

    private val scores = CatalogPage("titles.scores", trKey("Scores"), "", listOf(
        Section(
            s.scores.map { x -> toggle(x, SCORE_NAMES.getValue(x.key)) },
            subtitle = trKey("A title's page shows two of these: IMDb and Rotten Tomatoes, or the next best it has. An anime's page shows three, MyAnimeList first."),
        ),
    ))

    // ------------------------------------------------------------ advanced

    private val strict = { s.addonOnlyMetadata.value }
    private val supplies = trKey("Loaf supplies titles and descriptions. Turn it off when an installed metadata addon supplies them instead.")

    private val advanced = CatalogPage("advanced", trKey("Advanced"), "loaf.advanced", listOf(
        Section(listOf(
            Row("addonTimeoutSec", trKey("Addon wait time"), Control.Menu({ s.addonTimeoutSec.options.map(::seconds) }, { json(s.addonTimeoutSec.value) }, { s.addonTimeoutSec.set((it as JsonPrimitive).content.toInt()) })),
            toggle(s.instantPlaybackPreparation, trKey("Instant playback preparation"),
                trKey("Prepares cached debrid sources while you browse the picker so Play can start sooner. May create or update transfers on your debrid account before you press Play. P2P sources are excluded.")),
            toggle(s.animePreferImdbStreams, trKey("Prefer IMDb IDs for anime")),
            toggle(s.autoNextStreamOnStall, trKey("Auto-skip stalled streams"),
                trKey("If a stream hasn't started playing in time (a dead source or an addon that's down), automatically try the next available stream. Off by default.")),
            Row("autoNextStreamOnStallSec", trKey("How long to wait first"), Control.Menu({ s.autoNextStreamOnStallSec.options.map(::seconds) }, { json(s.autoNextStreamOnStallSec.value) }, { s.autoNextStreamOnStallSec.set((it as JsonPrimitive).content.toInt()) }),
                shown = { s.autoNextStreamOnStall.value }),
        ), trKey("Streams")),
        Section(listOf(point(s.nonAnimeWatchedThreshold, trKey("Movies and series")), point(s.animeWatchedThreshold, trKey("Anime series and films"))), trKey("Counts as watched")),
        Section(listOf(
            toggle(s.mpvDownmixStereo, trKey("Mix surround sound down to stereo")),
            Row("trackBlockWords", trKey("Never auto-select tracks containing"), Control.Typed(trKey("commentary, descriptive"), { s.blockedWords }, { s.blockedWords = it })),
        ), trKey("Audio")),
        Section(listOf(menu(s.episodeOrderProvider, trKey("Episode ordering"), options = listOf("tvdb" to "TVDB", "tmdb" to "TMDB"), segments = true)), trKey("Episode order")),
        Section(listOf(
            toggle(s.searchTmdbTopMatch, trKey("Use TMDB for Top Match in search"),
                trKey("Use your saved TMDB key for Top Match, even in addon-only mode. If unavailable or turned off, use your highest-priority metadata addon's search results."), shown = hasTmdb),
            toggle(s.cinemetaEnabled, trKey("Use Loaf for title details"), supplies, rests = strict, says = {
                when {
                    strict() -> tr("Controlled by disabled built-in metadata")
                    s.cinemetaEnabled.value || f.hasMetaAddon -> null
                    else -> tr(supplies) + "\n" + tr("No metadata addon detected. Loaf supplies them anyway so titles still load, but turn this back on unless you are installing one.")
                }
            }),
            toggle(s.imdbApiFallback, trKey("Use free IMDb data without a TMDB key"),
                trKey("With no TMDB key, the About panel pulls cast, crew, and title info from a free IMDb source. TMDB is still used whenever a key is set."),
                rests = strict, says = { if (strict()) tr("Controlled by disabled built-in metadata") else null }),
            toggle(s.addonOnlyMetadata, trKey("Disable built-in metadata"), trKey("Use installed addons and providers you configured. Disable Loaf's keyless built-in metadata and fallbacks.")),
        ), trKey("Titles and descriptions")),
        Section(listOf(
            toggle(s.libraryPerProfile, trKey("Keep each profile's library separate"),
                trKey("Profiles that share this Stremio account each get their own watchlist, watched marks and Continue Watching. Everything already in the account stays with the main profile. Stremio's own apps still show the whole library."),
                shown = { f.isMain && f.sharesStremio }),
            toggle(s.libraryBookmarkedOnly, trKey("Watchlist shows only saved titles"), shown = { f.hasStremioLogin }),
        ), trKey("Library")),
        Section(listOf(toggle(s.feedLocaleBias, trKey("Favour titles from where you are"))), trKey("Discover"), shown = hasTmdb),
        Section(listOf(
            Row("showAdultAddons", trKey("Show adult addons"), Control.Adult),
        )),
    ))

    // ------------------------------------------------------------ trackers

    private val simklRails = { s.simklHomeRailsEnabled.value }

    private fun rail(kind: String, list: String, label: String, desc: String) =
        toggle(s.simklRail(kind, list), label, desc, shown = simklRails)

    /** The second needs the first. */
    private fun progress(t: Tracker, sync: PhoneSettings.Flag, syncs: String, again: PhoneSettings.Flag, counts: String) = Section(
        listOf(toggle(sync, syncs), toggle(again, counts, shown = { sync.value })),
        subtitle = trKey("Watching an anime you already finished marks it as Rewatching and counts the rewatch, instead of resetting your progress."), shown = { f.connected(t) },
    )

    private fun tracker(id: String, label: String, vararg sections: Section) = CatalogPage("trackers.$id", label, "", sections.toList())
    private fun top(id: String, label: String) = places(label).let { Section(places = listOf(Row("$id#", label, Control.Place))) }

    private val trackers: List<CatalogPage> get() = listOfNotNull(
        tracker("trakt", "Trakt", top("trakt", "Trakt"), Section(
            places = listOf(Row("trakt#export", trKey("Export to Trakt"), Control.Place), Row("trakt#import", trKey("Import from Trakt"), Control.Place)), shown = { f.connected(Tracker.Trakt) },
        )),
        tracker("simkl", "Simkl", top("simkl", "Simkl"),
            Section(listOf(toggle(s.simklScrobbleEnabled, trKey("Scrobble to Simkl"))), shown = { f.connected(Tracker.Simkl) }),
            Section(listOf(
                toggle(s.simklHomeRailsEnabled, trKey("Show Simkl rails on Home")),
                toggle(s.simklUpNextRailEnabled, trKey("Show Up Next on Simkl rail"), shown = simklRails), toggle(s.simklTrendingRailEnabled, trKey("Show Simkl Trending Today rail"), shown = simklRails),
                rail("movies", "plantowatch", trKey("Movies"), trKey("Plan to Watch")), rail("shows", "watching", trKey("TV Shows"), trKey("Watching")), rail("shows", "plantowatch", trKey("TV Shows"), trKey("Plan to Watch")),
                rail("anime", "watching", trKey("Anime"), trKey("Watching")), rail("anime", "plantowatch", trKey("Anime"), trKey("Plan to Watch")),
            ), trKey("Home"), shown = { f.connected(Tracker.Simkl) }),
        ),
        tracker("anilist", "AniList", top("anilist", "AniList"), progress(Tracker.AniList, s.anilistAutoSync, trKey("Sync watch progress with AniList"), s.anilistCountRewatches, trKey("Count AniList rewatches"))),
        tracker("mal", "MyAnimeList", top("mal", "MyAnimeList"), progress(Tracker.Mal, s.malAutoSync, trKey("Sync watch progress with MyAnimeList"), s.malCountRewatches, trKey("Count MyAnimeList rewatches")))
            .takeIf { f.offers(Tracker.Mal) },
        tracker("letterboxd", "Letterboxd", Section(places = listOf(
            Row("letterboxd#site", trKey("Open stremboxd.com"), Control.Place),
            Row("letterboxd#address", trKey("Your stremboxd.com address"), Control.Place, shown = { !f.letterboxdConnected }),
        ))),
        tracker("publicmeta", "PublicMetaDB", top("publicmetadb", "PublicMetaDB"),
            Section(listOf(toggle(s.publicmetadbScrobbleEnabled, trKey("Scrobble playback progress"))), shown = { f.publicMetaConnected })),
    )

    // ------------------------------------------------------------ all

    /** What the first page's tiles ask of the app. */
    val facts: SettingsFacts get() = f

    val pages: List<CatalogPage> by lazy {
        listOf(
            own("profiles", trKey("Profiles"), "person.2", trKey("Add profile"), trKey("Kids profile"), trKey("Parent PIN"), trKey("Daily watch time"), trKey("Privileges for secondary profiles")),
            own("harbor", trKey("Loaf account"), "person.fill", trKey("Active sessions"), trKey("Add a device"), trKey("Recovery key"), trKey("Sign out"), trKey("Delete Loaf account")),
            own("stremio", trKey("Import from Stremio"), "loaf.import", trKey("Stremio account")),
            own("addons", trKey("Addons"), "puzzlepiece.extension", trKey("Installed addons"), trKey("Add from URL")),
            sources, metadata,
            CatalogPage("trackers", trKey("Trackers"), "arrow.triangle.2.circlepath", listOf(Section(places = trackers.map { Row("go.${it.id}", it.label, Control.Lead(Stop.Page(it.id))) }))),
            playback, subtitles, subtitleSources, subtitleLook, languages, home, homeRows, homeServices, homeContinue, titles, scores,
            own("storage", trKey("Storage"), "internaldrive", trKey("Downloads"), trKey("Delete what I've watched"), trKey("Delete by itself after watching"), trKey("Limit for all downloads"), trKey("Use mobile data"), trKey("Pictures"), trKey("Lists and pages"), trKey("Temporary files")),
            own("usage", trKey("Data usage"), "chart.pie", trKey("Mobile data limit"), trKey("Mobile data"), trKey("Wi-Fi")),
            advanced,
            own("about", trKey("About"), "info.circle", trKey("Version"), trKey("Terms of Use"), trKey("Privacy Policy"), trKey("Acknowledgements")),
        ) + trackers
    }

    fun page(id: String): CatalogPage? = pages.firstOrNull { it.id == id }

    /** The rows of one choice's options, where `key` is such a choice. */
    fun checksOf(key: String): List<Row> = pages.asSequence().flatMap { it.sections }.flatMap { it.rows }.filter { it.control is Control.Check && it.id.startsWith("$key=") }.toList()

    fun row(id: String): Row? = pages.asSequence().flatMap { it.sections }.flatMap { it.rows }.firstOrNull { it.id == id }

    class Hit(val page: CatalogPage, val row: Row)

    /** Every row there is to find; [refused]: pages the profile may not see. */
    fun hits(refused: Set<String> = emptySet()): List<Hit> = pages.filter { it.id !in refused }.flatMap { p ->
        p.sections.filter { it.shown() }.flatMap { it.places ?: it.rows }.filter { it.shown() }.map { Hit(p, it) }
    }

    /** By their names and the words the Mac has for them, in the picked language and in English. */
    fun search(hits: List<Hit>, query: String): List<Hit> = SettingsSearch(hits.map { h ->
        val words = listOfNotNull(h.row.label, h.row.desc, h.page.label)
        SettingsSearch.Entry(tr(h.row.label), words + listOfNotNull(h.row.desc, h.page.label).map { tr(it) })
    }).matches(query).map { hits[it] }

    companion object {
        val debridKeys = listOf(
            KeyRow("rdKey", "Real-Debrid", "", trKey("API token")), KeyRow("tbKey", "TorBox", "", trKey("API key")), KeyRow("adKey", "AllDebrid", "", trKey("API key")),
            KeyRow("pmKey", "Premiumize", "", trKey("API key")), KeyRow("dlKey", "Debrid-Link", "", trKey("API key")),
        )
        val metadataKeys = listOf(
            KeyRow("tmdbKey", "TMDB", trKey("Trending, Popular, In Theaters, and the per service rails."), trKey("v3 API key")),
            KeyRow("omdbKey", "OMDb", trKey("Real IMDb and Rotten Tomatoes scores."), trKey("8-character key")),
            KeyRow("tvdbKey", "TheTVDB", trKey("Episode titles, network info, and the alternate orderings."), trKey("subscriber API key")),
            KeyRow("mdblistKey", "MDBList", trKey("Letterboxd, Trakt, Metacritic, and audience scores."), trKey("mdblist api key")),
            KeyRow("fanartKey", "Fanart.tv", trKey("Logos and backdrops where TMDB comes up empty."), trKey("personal key")),
            KeyRow("rpdbKey", "RPDB", trKey("Paid. Bakes scores into the poster image itself."), trKey("rpdb key")),
        )
        val skipKeys = listOf(KeyRow("theIntroDbKey", trKey("TheIntroDB · intro and credits timing"), "theintrodb.org", trKey("Paste your TheIntroDB API key")))
        val subtitleKeys = listOf(
            KeyRow("opensubtitlesApiKey", trKey("OpenSubtitles API key"), trKey("Searching works without a key. Adding one lets Loaf line subtitles up with the audio on its own."), trKey("Paste your OpenSubtitles API key"),
                trKey("Get a free key at opensubtitles.com") to "https://www.opensubtitles.com/consumers"),
            KeyRow("subdlApiKey", trKey("SUBDL API key"), trKey("SUBDL returns nothing until a key is saved here."), trKey("Paste your SUBDL API key"), trKey("Get a free key at subdl.com") to "https://subdl.com/panel/api"),
            KeyRow("subsourceApiKey", trKey("Subsource API key"), trKey("Subsource returns nothing until a key is saved here."), trKey("Paste your Subsource API key"), trKey("Get your key at subsource.net") to "https://subsource.net"),
        )
        fun keyRow(field: String): KeyRow? = (debridKeys + metadataKeys + subtitleKeys + skipKeys).firstOrNull { it.field == field }

        private val SCORE_NAMES = mapOf(
            "showImdbDetail" to "IMDb", "showRtDetail" to "Rotten Tomatoes", "showRtAudienceDetail" to trKey("Rotten Tomatoes Audience"), "showMetacriticDetail" to "Metacritic",
            "showLetterboxdDetail" to "Letterboxd", "showTmdbDetail" to "TMDB", "showTraktDetail" to "Trakt", "showSimklDetail" to "Simkl", "showMdblistDetail" to "MDBList",
            "showMalDetail" to "MyAnimeList",
        )

        /** What Simkl's own settings go back to once it is disconnected. */
        val simklUsual: Map<String, JsonElement?> = mapOf(
            "useSimklAvatar" to JsonPrimitive(false), "simklScrobbleEnabled" to JsonPrimitive(true), "simklEnableUserRatings" to JsonPrimitive(true),
            "simklHomeRailsEnabled" to JsonPrimitive(false), "simklUpNextRailEnabled" to JsonPrimitive(false), "simklTrendingRailEnabled" to JsonPrimitive(false),
            "showSimklBadge" to JsonPrimitive(true),
            "simklGranularFilters" to JsonObject(mapOf("movies" to listOf("plantowatch"), "shows" to listOf("watching", "plantowatch"), "anime" to listOf("watching", "plantowatch"))
                .mapValues { (_, lists) -> JsonObject(lists.associateWith { JsonPrimitive(true) }) }),
        )

        /** The pages that lead to [page], by the phone's name for it or by the Mac's, which the shared files ask for. */
        fun way(page: String?): List<Stop> {
            val id = when (page) {
                null, "root" -> return emptyList()
                "streaming", "streamFilters" -> "sources"
                "account" -> "harbor"
                "appearance" -> "home"
                else -> page
            }
            val over = id.substringBefore('.')
            return if (over == id) listOf(Stop.Page(id)) else listOf(Stop.Page(over), Stop.Page(id))
        }
    }
}
