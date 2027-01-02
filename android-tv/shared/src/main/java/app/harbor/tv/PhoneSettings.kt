package app.harbor.tv

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull

/**
 * Every setting the phone's pages show (ios SettingsList.swift), each with its kind, under the Mac's
 * field and with the Mac's default. `document`: the profile's settings as they are synced, null before
 * it has any; `device`: this device's part of them; `write`: [SettingsWriter], by way of the app, which
 * shows a change at once.
 */
class PhoneSettings(
    private val document: () -> JsonObject?,
    private val device: () -> JsonObject,
    private val write: (Map<String, JsonElement?>) -> Unit,
) {
    /** Told the fields a hand changed here: the phone remembers them for the search of Settings. */
    var changed: (Set<String>) -> Unit = {}

    /** A setting as the profile (or this device) has it, else the Mac's default. */
    fun raw(key: String): JsonElement? {
        val doc = document()
        return when {
            SettingScope.of(key) == SettingScope.Device -> device()[key] ?: MacDefaults.settings[key] ?: deviceDefaults[key]
            // On, it only counts when it was switched on in one of these apps: a title page opens at its top (mac-chrome.ts).
            key == "resumeDetailScroll" && doc?.get("_macDetailTopV1").on() != true -> JsonPrimitive(false)
            // Off is only what the setting began as, unless it was picked: a picture doesn't pop in by itself.
            key == "posterEffect" && doc?.get("_macPosterEffectV1").on() != true && (doc?.get(key).text() ?: "off") == "off" -> JsonPrimitive("fade")
            // The film's own lettering and its marks stand over it until somebody switches them off.
            key in ONCE_PICKED && doc?.get(ONCE_PICKED.getValue(key)).on() != true -> JsonPrimitive(true)
            else -> doc?.get(key) ?: MacDefaults.settings[key] ?: deviceDefaults[key]
        }
    }

    /** `changes` as they are written, with the marks that say a choice was made rather than left over. */
    fun change(changes: Map<String, JsonElement?>) {
        if (changes.isEmpty()) return
        val marks = buildMap {
            if ("resumeDetailScroll" in changes) put("_macDetailTopV1", JsonPrimitive(true))
            if ("posterEffect" in changes) put("_macPosterEffectV1", JsonPrimitive(true))
            for ((key, picked) in ONCE_PICKED) if (key in changes) put(picked, JsonPrimitive(true))
            if ("libraryPerProfile" in changes) put("_libraryPerProfileV1", JsonPrimitive(true))
        }
        write(changes + marks)
        changed(changes.keys)
    }

    /** One field: what it is now, and another choice for it. */
    abstract inner class Setting<T>(val key: String) {
        abstract val value: T
        abstract fun set(value: T)
        override fun toString() = key
    }

    open inner class Flag(key: String) : Setting<Boolean>(key) {
        override val value: Boolean get() = raw(key).on() ?: false
        override fun set(value: Boolean) = change(mapOf(key to JsonPrimitive(value)))
    }

    /** One of `options`, in the order they are offered. */
    open inner class Choice(key: String, val options: List<String>) : Setting<String>(key) {
        override val value: String get() = raw(key).text().orEmpty()
        override fun set(value: String) = change(mapOf(key to JsonPrimitive(value)))
    }

    /** Free text, a language or a colour ("#rrggbb"). */
    inner class Text(key: String) : Setting<String>(key) {
        override val value: String get() = raw(key).text().orEmpty()
        override fun set(value: String) = change(mapOf(key to JsonPrimitive(value)))
    }

    /** One of a few whole numbers. */
    inner class Pick(key: String, val options: List<Int>) : Setting<Int>(key) {
        override val value: Int get() = raw(key).number()?.toInt() ?: options.first()
        override fun set(value: Int) = change(mapOf(key to JsonPrimitive(value)))
    }

    /** A slider's. Kept to its range and steps, and a whole number written as one, as the Mac's sliders do. */
    inner class Slide(key: String, val range: ClosedFloatingPointRange<Double>, val step: Double) : Setting<Double>(key) {
        override val value: Double get() = (raw(key).number() ?: range.start).coerceIn(range)
        override fun set(value: Double) {
            val at = range.start + Math.round((value.coerceIn(range) - range.start) / step) * step
            val kept = java.math.BigDecimal(at).setScale(3, java.math.RoundingMode.HALF_UP).toDouble().coerceIn(range)
            change(mapOf(key to if (kept % 1.0 == 0.0) JsonPrimitive(kept.toLong()) else JsonPrimitive(kept)))
        }
    }

    /** Names in the order they are looked for. */
    inner class Order(key: String, /** The list can ask for a title's own language ("Original"). */ val original: Boolean = false) : Setting<List<String>>(key) {
        override val value: List<String> get() = (raw(key) as? JsonArray).orEmpty().mapNotNull { it.text() }
        override fun set(value: List<String>) = change(mapOf(key to JsonArray(value.distinct().map(::JsonPrimitive))))
    }

    /** From how far in something counts as watched, in percent; null: the app decides. */
    inner class Point(key: String) : Setting<Int?>(key) {
        val options: List<Int?> = listOf(null) + (50..100 step 5)
        override val value: Int? get() = raw(key).number()?.toInt()
        override fun set(value: Int?) = change(mapOf(key to (value?.let(::JsonPrimitive) ?: JsonNull)))
    }

    /** A switch inside an object: the rest of the object stays as it is. */
    inner class Part(key: String, private val path: List<String>, private val usual: Boolean) : Setting<Boolean>(key) {
        override val value: Boolean get() = path.fold(raw(key)) { o, k -> (o as? JsonObject)?.get(k) }.on() ?: usual
        override fun set(value: Boolean) = change(mapOf(key to put(raw(key) as? JsonObject, path, JsonPrimitive(value))))
        private fun put(o: JsonObject?, path: List<String>, value: JsonElement): JsonObject =
            JsonObject(o.orEmpty() + (path.first() to if (path.size == 1) value else put(o?.get(path.first()) as? JsonObject, path.drop(1), value)))
        override fun toString() = (listOf(key) + path).joinToString(".")
    }

    // ------------------------------------------------------------ sources

    val streamFilterLevel = Choice("streamFilterLevel", listOf("strict", "balanced", "off"))
    val streamSort = Choice("streamSort", listOf("harbor", "addon"))
    val preferredLanguages = Order("preferredLanguages")
    val requirePreferredLanguage = Flag("requirePreferredLanguage")

    // ------------------------------------------------------------ playback

    val instantPlay = Flag("instantPlay")
    val resumePlayback = Flag("resumePlayback")
    val resumePrompt = Flag("resumePrompt")
    val rememberLastStream = Flag("rememberLastStream")
    val seasonSourceLock = Flag("seasonSourceLock")
    /** -1: by itself, 0: off. */
    val nextEpisodeLeadSec = Pick("nextEpisodeLeadSec", listOf(-1, 0, 30, 45, 60, 90, 120))
    val autoPlayNextEpisode = Flag("autoPlayNextEpisode")
    val stillWatching = Flag("stillWatching")
    val stillWatchingAfter = Pick("stillWatchingAfter", listOf(2, 3, 4, 5))
    val keepSourceNextEpisode = Flag("keepSourceNextEpisode")
    val showSkipButton = Flag("showSkipButton")
    val skipButtonHideSec = Pick("skipButtonHideSec", listOf(0, 5, 10, 15, 30))
    val autoSkipIntro = Flag("autoSkipIntro")
    val autoSkipRecap = Flag("autoSkipRecap")
    val autoSkipOutro = Flag("autoSkipOutro")
    val seekBackStepSec = Pick("seekBackStepSec", SEEK_STEPS)
    val seekForwardStepSec = Pick("seekForwardStepSec", SEEK_STEPS)
    val seekPreviewEnabled = Flag("seekPreviewEnabled")
    val audioProfile = Choice("audioProfile", listOf("off", "bass", "voice", "bass-reduce", "night"))
    val audioNormalize = Flag("audioNormalize")
    val showQualityInfo = Flag("showQualityInfo")
    val playerTitleLogo = Flag("playerTitleLogo")
    /** This device's: picture in picture when the app is left. */
    val pipOnLeave = Flag("pipOnLeave")
    /** This device's: what a downloaded title's Play does ("ask", "local", "stream"). */
    val localPlaybackMode = Choice("localPlaybackMode", listOf("ask", "local", "stream"))

    // ------------------------------------------------------------ subtitles

    val preferredSubLangs = Order("preferredSubLangs")
    val subtitlesOffByDefault = Flag("subtitlesOffByDefault")
    val preferEmbeddedSubs = Flag("preferEmbeddedSubs")
    val subtitleAutoUpgrade = Flag("subtitleAutoUpgrade")
    val forcedSubsWhenNativeAudio = Flag("forcedSubsWhenNativeAudio")
    val subHideSdh = Flag("subHideSdh")
    val subShowInPip = Flag("subShowInPip")
    /** One of [settingsLanguages], blank for none. */
    val secondarySubLang = Text("secondarySubLang")
    val subSecondaryPlacement = Choice("subSecondaryPlacement", listOf("top", "bottom"))
    val subSecondaryScale = Slide("subSecondaryScale", 0.4..1.4, 0.05)

    /** Where subtitles are looked for, by name: "opensubtitles", "wyzie", "addons", "subdl", "subsource". */
    fun subtitleSource(name: String) = Part("subProvidersEnabled", listOf(name), usual = name == "opensubtitles" || name == "addons")

    val subFontSize = Slide("subFontSize", 16.0..120.0, 1.0)
    val subBold = Flag("subBold")
    val subAlignX = Choice("subAlignX", listOf("left", "center", "right"))
    val subMarginY = Slide("subMarginY", 0.0..100.0, 1.0)
    val subLiftAboveControls = Flag("subLiftAboveControls")
    val subStyle = Choice("subStyle", listOf("shadow", "outline", "box"))
    val subBoxOpacity = Slide("subBoxOpacity", 0.2..1.0, 0.05)
    val subBoxColor = Text("subBoxColor")
    val subBorderSize = Slide("subBorderSize", 1.0..6.0, 0.5)
    val subFontColor = Text("subFontColor")
    val subBorderColor = Text("subBorderColor")
    val subOpacity = Slide("subOpacity", 0.2..1.0, 0.05)

    /** How far a file's own (ASS) look gives way to the profile's. */
    val subAssOverride = object : Choice("subAssOverride", listOf("no", "scale", "font", "force")) {
        override val value: String
            get() {
                val own = raw(key).text()?.takeIf { it in options || it == "strip" } ?: "no"
                // The released app's "Match my size" beside the file's look.
                return if (own == "strip") "force" else if (own == "no" && raw("subAssNormalizeSize").on() == true) "scale" else own
            }
        override fun set(value: String) = change(mapOf(key to JsonPrimitive(value), "subAssNormalizeSize" to JsonPrimitive(false)))
    }

    fun resetSubtitleLook() = change(LOOK.associateWith { MacDefaults.settings[it] })

    // ------------------------------------------------------------ languages

    val uiLanguage = Text("uiLanguage")
    val region = Choice("region", Region.all)
    /** As TMDB names them ("de-DE"); blank is English. */
    val tmdbLanguage = Text("tmdbLanguage")
    val translateTitles = Flag("translateTitles")
    val translateDescriptions = Flag("translateDescriptions")
    val animeTitleLanguage = Choice("animeTitleLanguage", listOf("english", "romaji", "native"))
    val preferredAudioLangs = Order("preferredAudioLangs", original = true)
    val tmdbImageLangs = Order("tmdbImageLangs", original = true)

    /** The region's languages throughout, once the person says so ([Region.languages]). */
    fun use(l: Region.Languages) {
        fun first(name: String, list: Order) = JsonArray((listOf(name) + list.value.filter { it != name }).map(::JsonPrimitive))
        change(mapOf(
            uiLanguage.key to JsonPrimitive(l.app), tmdbLanguage.key to JsonPrimitive(l.titles), preferredLanguages.key to first(l.audio, preferredLanguages),
            preferredSubLangs.key to first(l.subtitles, preferredSubLangs), preferredAudioLangs.key to first(l.audio, preferredAudioLangs),
        ))
    }

    // ------------------------------------------------------------ home

    val homeMode = Choice("homeMode", listOf("harbor", "classic"))
    val heroFeed = Choice("heroFeed", listOf("trending", "trakt", "simkl", "classic"))
    val hideWatchedInHero = Flag("hideWatchedInHero")
    val homeLanguages = Order("homeLanguages")
    val homeNewEpisodes = Flag("homeNewEpisodes")
    val homeShowAllAddonRows = Flag("homeShowAllAddonRows")
    val showWatchedBadge = Flag("showWatchedBadge")
    val hideWatchedInCatalogs = Flag("hideWatchedInCatalogs")
    val hideUnreleased = Flag("hideUnreleased")

    val cwAdvanceNext = Flag("cwAdvanceNext")
    val cwHideCaughtUp = Flag("cwHideCaughtUp")
    val animeCwEnd = Choice("animeCwEnd", listOf("hide", "timer"))
    val cwPlayUnreleased = Flag("cwPlayUnreleased")
    val animeOnlyInAnimeRoom = Flag("animeOnlyInAnimeRoom")
    val cwPerProfile = Flag("cwPerProfile")
    val cwClearProviderProgress = Flag("cwClearProviderProgress")
    val cwPreferEpisodeStill = Flag("cwPreferEpisodeStill")

    /** Where Continue Watching is gathered from: "library", "local", "trakt", "simkl", "publicmetadb". */
    fun continueSource(name: String) = Part("cwSources", listOf(name), usual = name == "library" || name == "local")

    /** With Continue Watching kept apart, what is here is all there is: only "local" can be chosen. */
    fun continueSourceLocked(name: String): Boolean = cwPerProfile.value && name != "local"

    // ------------------------------------------------------------ title pages

    val hideSpoilers = Flag("hideSpoilers")
    val spoilerHideThumbnails = Flag("spoilerHideThumbnails")
    val spoilerHideTitles = Flag("spoilerHideTitles")
    val spoilerHideDescriptions = Flag("spoilerHideDescriptions")
    val blurEpisodes = Flag("blurEpisodes")
    val spoilerSkipNext = Flag("spoilerSkipNext")
    val showEpisodeRating = Flag("showEpisodeRating")
    val showEpisodeDescription = Flag("showEpisodeDescription")
    val hdEpisodeImages = Flag("hdEpisodeImages")
    val episodeArcGroups = Flag("episodeArcGroups")
    val showTraktComments = Flag("showTraktComments")
    val blurComments = Flag("blurComments")
    val showAnilistComments = Flag("showAnilistComments")
    val anilistBlurComments = Flag("anilistBlurComments")

    /** Whoever turns one on wants to see it, also where they were all hidden once: the others then stay hidden. */
    inner class Score(key: String) : Setting<Boolean>(key) {
        private val shows get() = raw("showDetailRatings").on() != false
        override val value: Boolean get() = shows && raw(key).on() != false
        override fun set(value: Boolean) = change(buildMap {
            if (!shows) SCORES.forEach { put(it, JsonPrimitive(false)) }
            put(key, JsonPrimitive(value))
            put("showDetailRatings", JsonPrimitive(true))
        })
    }

    /** In the order the page lists them. */
    val scores: List<Score> = SCORES.map { Score(it) }

    // ------------------------------------------------------------ advanced

    val addonTimeoutSec = Pick("addonTimeoutSec", listOf(15, 30, 45, 60, 90))
    val instantPlaybackPreparation = Flag("instantPlaybackPreparation")
    val animePreferImdbStreams = Flag("animePreferImdbStreams")
    val autoNextStreamOnStall = Flag("autoNextStreamOnStall")
    val autoNextStreamOnStallSec = Pick("autoNextStreamOnStallSec", listOf(10, 20, 30, 45, 60))
    val nonAnimeWatchedThreshold = Point("nonAnimeWatchedThreshold")
    val animeWatchedThreshold = Point("animeWatchedThreshold")
    val mpvDownmixStereo = Flag("mpvDownmixStereo")
    val trackBlockWords = Order("trackBlockWords")

    /** "commentary, descriptive", as it is typed. */
    var blockedWords: String
        get() = trackBlockWords.value.joinToString(", ")
        set(typed) = trackBlockWords.set(typed.split(',').map { it.trim() }.filter { it.isNotEmpty() })

    val episodeOrderProvider = object : Choice("episodeOrderProvider", listOf("tvdb", "tmdb")) {
        override fun set(value: String) = change(mapOf("tvdbOrderPanel" to JsonPrimitive(value == "tvdb"), key to JsonPrimitive(value)))
    }
    val searchTmdbTopMatch = Flag("searchTmdbTopMatch")
    val cinemetaEnabled = Flag("cinemetaEnabled")
    val imdbApiFallback = Flag("imdbApiFallback")
    val addonOnlyMetadata = Flag("addonOnlyMetadata")

    /** Whether profiles sharing a Stremio login have a library each: off only when that was chosen, not left over from an older default. */
    val libraryPerProfile = object : Flag("libraryPerProfile") {
        override val value: Boolean get() = librariesSeparate(document())
    }
    val libraryBookmarkedOnly = Flag("libraryBookmarkedOnly")
    val feedLocaleBias = Flag("feedLocaleBias")
    /** Turned on only after the age questions. */
    val showAdultAddons = Flag("showAdultAddons")

    // ------------------------------------------------------------ trackers

    val simklScrobbleEnabled = Flag("simklScrobbleEnabled")
    val simklHomeRailsEnabled = Flag("simklHomeRailsEnabled")
    val simklUpNextRailEnabled = Flag("simklUpNextRailEnabled")
    val simklTrendingRailEnabled = Flag("simklTrendingRailEnabled")

    /** `kind`: "movies", "shows", "anime"; `list`: "watching", "plantowatch". */
    fun simklRail(kind: String, list: String) = Part("simklGranularFilters", listOf(kind, list), usual = true)

    val anilistAutoSync = Flag("anilistAutoSync")
    val anilistCountRewatches = Flag("anilistCountRewatches")
    val malAutoSync = Flag("malAutoSync")
    val malCountRewatches = Flag("malCountRewatches")
    val publicmetadbScrobbleEnabled = Flag("publicmetadbScrobbleEnabled")

    companion object {
        /** What the other apps begin with switched off, and what says it was picked in one of these. */
        private val ONCE_PICKED = mapOf("playerTitleLogo" to "_macPlayerTitleLogoV1", "showQualityInfo" to "_macShowQualityInfoV1")

        private val SEEK_STEPS = listOf(5, 10, 15, 30, 60, 90)

        internal val LOOK = listOf(
            "subFontSize", "subBold", "subAlignX", "subMarginY", "subStyle", "subBoxOpacity", "subBoxColor", "subBorderSize", "subFontColor",
            "subBorderColor", "subOpacity", "subAssOverride", "subAssNormalizeSize",
        )

        private val SCORES = listOf(
            "showImdbDetail", "showRtDetail", "showRtAudienceDetail", "showMetacriticDetail", "showLetterboxdDetail", "showTmdbDetail",
            "showTraktDetail", "showSimklDetail", "showMdblistDetail", "showMalDetail",
        )

        /** What the Mac's defaults leave to each device (SettingsCenter.swift). */
        internal val deviceDefaults: Map<String, JsonElement> = mapOf(
            "localPlaybackMode" to JsonPrimitive("ask"), "pipBehavior" to JsonPrimitive("resize"), "pipOnLeave" to JsonPrimitive(true),
            "audioDevice" to JsonPrimitive(""), "deleteWatchedDownloads" to JsonPrimitive(false), "episodeAutoScroll" to JsonPrimitive(true),
            "localAutoScan" to JsonPrimitive(true), "localMinFileSizeMb" to JsonPrimitive(50), "betaUpdates" to JsonPrimitive(false),
        )

        private fun JsonElement?.text(): String? = (this as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull
        private fun JsonElement?.number(): Double? = (this as? JsonPrimitive)?.doubleOrNull
        /** Swift's looseBool: an old build's "true" and 1 count. */
        private fun JsonElement?.on(): Boolean? = when ((this as? JsonPrimitive)?.contentOrNull) { "true", "1" -> true; "false", "0" -> false; else -> null }
    }
}

/** The countries to watch from, and the languages that go with each (locale-map.ts). */
object Region {
    val all = listOf(
        "US", "CA", "GB", "IE", "AU", "NZ", "DE", "FR", "ES", "IT", "NL", "SE", "NO", "DK", "FI", "PL", "PT", "BR", "MX", "AR", "CL", "CO",
        "JP", "KR", "IN", "ID", "TH", "PH", "SG", "MY", "TW", "HK", "TR", "AE", "SA", "ZA",
    )

    fun name(code: String, language: String): String =
        java.util.Locale("", code).getDisplayCountry(java.util.Locale.forLanguageTag(language)).ifEmpty { code }

    data class Languages(val app: String, val titles: String, val audio: String, val subtitles: String)

    /** Null where English is right already. */
    fun languages(code: String): Languages? {
        fun one(app: String, name: String) = Languages(app, "$app-$code", name, name)
        return when (code) {
            "AE", "SA" -> one("ar", "Arabic")
            "MX", "AR", "CL", "CO" -> Languages("es", "es-$code", "Spanish", "Spanish (Latin America)")
            "ES" -> one("es", "Spanish")
            "BR" -> Languages("pt", "pt-BR", "Portuguese", "Portuguese (Brazil)")
            "PT" -> one("pt", "Portuguese")
            "DE" -> one("de", "German")
            "FR" -> one("fr", "French")
            "IT" -> one("it", "Italian")
            "PL" -> one("pl", "Polish")
            "JP" -> one("ja", "Japanese")
            "KR" -> one("ko", "Korean")
            "IN" -> one("hi", "Hindi")
            "ID" -> one("id", "Indonesian")
            "TR" -> one("tr", "Turkish")
            else -> null
        }
    }
}

/** The languages TMDB can serve titles in, by the names people read them under. */
val titleLanguages: List<Pair<String, String>> = listOf(
    "es-ES" to "Español (España)", "es-MX" to "Español (Latinoamérica)", "fr-FR" to "Français", "de-DE" to "Deutsch", "it-IT" to "Italiano",
    "pt-BR" to "Português (Brasil)", "pt-PT" to "Português (Portugal)", "ja-JP" to "日本語", "ko-KR" to "한국어", "zh-CN" to "中文 (简体)",
    "ar-SA" to "العربية", "tr-TR" to "Türkçe", "ru-RU" to "Русский", "hi-IN" to "हिन्दी", "pl-PL" to "Polski", "nl-NL" to "Nederlands", "uk-UA" to "Українська",
)

/**
 * The languages Settings offers for sound, subtitles and sources, by the names every Loaf app stores
 * (ALL_LANGUAGE_NAMES in subtitles/language.ts).
 */
val settingsLanguages: List<String> = listOf(
    "English", "Spanish", "Spanish (Latin America)", "French", "German", "Italian", "Japanese", "Korean", "Chinese", "Russian",
    "Portuguese", "Portuguese (Brazil)", "Arabic", "Hindi", "Thai", "Vietnamese", "Turkish", "Polish", "Dutch", "Swedish",
    "Norwegian", "Danish", "Finnish", "Hebrew", "Indonesian", "Czech", "Greek", "Hungarian", "Romanian", "Ukrainian", "Tamil",
    "Telugu", "Malayalam", "Kannada", "Bengali", "Marathi", "Gujarati", "Punjabi", "Urdu", "Odia", "Assamese", "Nepali",
    "Sinhala", "Malay", "Filipino", "Burmese", "Khmer", "Lao", "Persian", "Pashto", "Kurdish", "Azerbaijani", "Georgian",
    "Armenian", "Kazakh", "Uzbek", "Bulgarian", "Serbian", "Croatian", "Bosnian", "Slovak", "Slovenian", "Lithuanian", "Latvian",
    "Estonian", "Icelandic", "Irish", "Catalan", "Basque", "Galician", "Welsh", "Maltese", "Albanian", "Macedonian", "Belarusian",
    "Swahili", "Amharic", "Afrikaans", "Hausa", "Yoruba", "Igbo", "Zulu",
)
