package app.harbor.phone

import app.harbor.phone.base.PhoneTab
import app.harbor.phone.pages.openTabs
import app.harbor.phone.pages.settings.Control
import app.harbor.phone.pages.settings.SettingsCatalog
import app.harbor.phone.pages.settings.SettingsFacts
import app.harbor.phone.pages.title.ImdbFree
import app.harbor.phone.player.twoOf
import app.harbor.tv.PhoneSettings
import app.harbor.tv.Tracker
import java.io.File
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * No dead switches: every row of Settings names who reads its field and acts on it, and that file
 * still says so. A new row fails here until it has a reader.
 */
class SettingsReadersTest {
    private class At(val file: String, val says: String)

    private val tv = "shared/src/main/java/app/harbor"
    private val ph = "phone/src/main/java/app/harbor/phone"

    private fun at(file: String, says: String) = At(file, says)
    private fun host(says: String) = at("$ph/player/AppFilmHost.kt", says)
    private fun look(says: String) = at("$tv/core/subtitles/SubtitleLook.kt", says)
    private fun home(says: String) = at("$tv/core/home/HomeModel.kt", says)
    private fun looks(says: String) = at("$tv/core/browse/TmdbBrowse.kt", says)
    private fun cw(says: String) = at("$tv/tv/ContinueNext.kt", says)
    private fun skip(says: String) = at("$tv/tv/Skip.kt", says)
    private fun sources(says: String) = at("$ph/sources/SourceCenter.kt", says)
    private fun picking(says: String) = at("$tv/core/picker/StreamChoices.kt", says)
    private fun rules(says: String) = at("$ph/pages/title/TitleRules.kt", says)
    private fun desk(says: String) = at("$ph/pages/title/AppTitleDesk.kt", says)
    private fun rails(says: String) = at("$tv/core/browse/TrackerShelves.kt", says)
    private fun model(says: String) = at("$tv/tv/AppModel.kt", says)

    /** By a row's id, or by what stands before its first dot. */
    private val readers: Map<String, At> = buildMap {
        for (k in listOf("rdKey", "tbKey", "adKey", "pmKey", "dlKey")) put(k, at("$tv/core/debrid/DebridService.kt", "\"$k\""))
        put("streamFilterLevel", picking("streamFilterLevel")); put("streamSort", picking("streamSort"))
        put("preferredLanguages", picking("preferredLanguages")); put("requirePreferredLanguage", picking("requirePreferredLanguage"))
        put("addonTimeoutSec", picking("addonTimeoutSec"))
        put("tmdbKey", desk("keyInUse(\"tmdbKey\")")); put("omdbKey", desk("keyInUse(\"omdbKey\")")); put("tvdbKey", desk("keyInUse(\"tvdbKey\")"))
        put("mdblistKey", desk("keyInUse(\"mdblistKey\")")); put("fanartKey", desk("keyInUse(\"fanartKey\")"))
        put("rpdbKey", at("$ph/base/AppCardDesk.kt", "keyInUse(\"rpdbKey\")"))
        put("instantPlay", sources("instantPlay")); put("rememberLastStream", sources("rememberLastStream"))
        put("seasonSourceLock", sources("seasonSourceLock")); put("keepSourceNextEpisode", sources("keepSourceNextEpisode"))
        put("instantPlaybackPreparation", sources("instantPlaybackPreparation")); put("animePreferImdbStreams", sources("animePreferImdbStreams"))
        put("resumePlayback", at("$ph/pages/title/TitlePlay.kt", "resumePlayback"))
        for (k in listOf("resumePrompt", "stillWatching", "stillWatchingAfter", "seekBackStepSec", "seekForwardStepSec", "seekPreviewEnabled"))
            put(k, host("\"$k\""))
        put("showQualityInfo", host("showQualityInfo.value"))
        put("autoPlayNextEpisode", model("\"autoPlayNextEpisode\""))
        put("nextEpisodeLeadSec", model("\"nextEpisodeLeadSec\""))
        put("showSkipButton", skip("showSkipButton")); put("skipButtonHideSec", skip("skipButtonHideSec"))
        put("autoSkipIntro", skip("autoSkipIntro")); put("autoSkipRecap", skip("autoSkipRecap")); put("autoSkipOutro", skip("autoSkipOutro"))
        put("theIntroDbKey", model("\"theIntroDbKey\""))
        put("audioProfile", model("\"audioProfile\"")); put("audioNormalize", model("\"audioNormalize\""))
        put("preferredSubLangs", at("$tv/tv/TrackLangs.kt", "preferredSubLangs")); put("preferredAudioLangs", at("$tv/tv/TrackLangs.kt", "preferredAudioLangs"))
        put("subtitlesOffByDefault", at("$tv/tv/TrackLangs.kt", "subtitlesOffByDefault"))
        for (k in listOf("preferEmbeddedSubs", "subtitleAutoUpgrade", "secondarySubLang", "subShowInPip", "forcedSubsWhenNativeAudio", "subSecondaryPlacement", "subSecondaryScale", "mpvDownmixStereo", "trackBlockWords", "autoNextStreamOnStall", "autoNextStreamOnStallSec"))
            put(k, host("\"$k\""))
        put("subHideSdh", look("\"subHideSdh\""))
        put("subProvidersEnabled", at("$tv/core/subtitles/OnlineSubtitles.kt", "subProvidersEnabled"))
        for (k in listOf("opensubtitlesApiKey", "subdlApiKey", "subsourceApiKey")) put(k, at("$tv/core/subtitles/SubtitleSearching.kt", "\"$k\""))
        for (k in listOf("subFontSize", "subBold", "subAlignX", "subMarginY", "subLiftAboveControls", "subStyle", "subBoxOpacity", "subBoxColor", "subBorderSize", "subFontColor", "subBorderColor", "subOpacity", "subAssOverride"))
            put(k, look("\"$k\""))
        // Puts the look's own fields back.
        put("look#reset", at("$tv/tv/PhoneSettings.kt", "fun resetSubtitleLook"))
        put("uiLanguage", at("$ph/base/PhoneParts.kt", "uiLanguage"))
        put("region", looks("\"region\"")); put("tmdbLanguage", looks("\"tmdbLanguage\"")); put("translateTitles", looks("translateTitles"))
        put("translateDescriptions", looks("translateDescriptions")); put("animeTitleLanguage", looks("animeTitleLanguage"))
        put("tmdbImageLangs", looks("tmdbImageLangs")); put("feedLocaleBias", looks("feedLocaleBias"))
        for (k in listOf("heroFeed", "hideWatchedInHero", "homeLanguages", "homeShowAllAddonRows", "hideWatchedInCatalogs", "hideUnreleased", "homeMode"))
            put(k, home(k))
        put("homeNewEpisodes", at("$ph/pages/home/AppBrowse.kt", "\"homeNewEpisodes\""))
        put("showWatchedBadge", at("$ph/base/AppCardDesk.kt", "\"showWatchedBadge\""))
        put("streaming", at("$tv/core/browse/TmdbBrowse.kt", "streaming"))
        for (k in listOf("cwAdvanceNext", "cwHideCaughtUp", "animeCwEnd", "cwPlayUnreleased", "animeOnlyInAnimeRoom", "cwPerProfile", "cwClearProviderProgress"))
            put(k, cw(k))
        for (k in listOf("cwSources.library", "cwSources.trakt", "cwSources.simkl", "cwSources.publicmetadb")) put(k, cw("cwSources"))
        put("cwSources.local", at("$ph/base/PhoneParts.kt", "app.downloadedTitle ="))
        put("cwPreferEpisodeStill", model("\"cwPreferEpisodeStill\""))
        for (k in listOf("hideSpoilers", "spoilerHideThumbnails", "spoilerHideTitles", "spoilerHideDescriptions", "spoilerSkipNext"))
            put(k, rules("\"$k\""))
        put("blurEpisodes", at("$ph/pages/title/EpisodePage.kt", "\"blurEpisodes\""))
        put("showEpisodeRating", at("$ph/pages/title/EpisodesPart.kt", "\"showEpisodeRating\""))
        put("showEpisodeDescription", at("$ph/pages/title/EpisodesPart.kt", "\"showEpisodeDescription\""))
        put("hdEpisodeImages", at("$ph/pages/title/EpisodesPart.kt", "\"hdEpisodeImages\""))
        put("episodeArcGroups", desk("\"episodeArcGroups\"")); put("showTraktComments", desk("\"showTraktComments\""))
        put("episodeOrderProvider", desk("\"episodeOrderProvider\""))
        put("blurComments", at("$ph/pages/title/TalkSheets.kt", "\"blurComments\""))
        put("showAnilistComments", at("$ph/base/AppTrackers.kt", "\"showAnilistComments\""))
        put("anilistBlurComments", at("$ph/pages/title/DetailsPart.kt", "\"anilistBlurComments\""))
        // The score toggles are read by the name the scores' list makes of each.
        for (k in listOf("showImdbDetail", "showRtDetail", "showMetacriticDetail", "showLetterboxdDetail", "showTmdbDetail", "showTraktDetail", "showMdblistDetail", "showMalDetail"))
            put(k, at("$tv/core/titles/TitleScores.kt", "settings?.get(s.pageField)"))
        put("showRtAudienceDetail", at("$tv/core/titles/TitleScores.kt", "settings?.get(s.pageField)"))
        put("showSimklDetail", desk("\"showSimklDetail\""))
        put("searchTmdbTopMatch", at("$ph/pages/search/AppSearchDesk.kt", "\"searchTmdbTopMatch\""))
        put("cinemetaEnabled", model("\"cinemetaEnabled\"")); put("addonOnlyMetadata", model("\"addonOnlyMetadata\""))
        put("imdbApiFallback", desk("\"imdbApiFallback\""))
        put("nonAnimeWatchedThreshold", at("$tv/tv/WatchedPoint.kt", "nonAnimeWatchedThreshold"))
        put("animeWatchedThreshold", at("$tv/tv/WatchedPoint.kt", "animeWatchedThreshold"))
        put("libraryPerProfile", at("$tv/core/library/LibraryRules.kt", "libraryPerProfile"))
        put("libraryBookmarkedOnly", at("$tv/core/library/TitleLibrary.kt", "libraryBookmarkedOnly"))
        put("showAdultAddons", at("$ph/base/PhoneParts.kt", "showAdultAddons"))
        put("simklScrobbleEnabled", at("$ph/base/PhoneParts.kt", "films.telling = all.telling"))
        for (k in listOf("simklHomeRailsEnabled", "simklUpNextRailEnabled", "simklTrendingRailEnabled", "simklGranularFilters")) put(k, rails(k))
        for (k in listOf("anilistAutoSync", "malAutoSync")) put(k, model("}AutoSync\""))
        for (k in listOf("anilistCountRewatches", "malCountRewatches")) put(k, model("}CountRewatches\""))
        put("publicmetadbScrobbleEnabled", host("model.placeKeeper("))

        // Rows of pages drawn by themselves, which search finds.
        put("#Daily watch time", host("model.watchedASecond()"))
        put("#Kids profile", model("kidRows(active?.age)"))
        put("#Parent PIN", model("pins.has("))
        put("#Privileges for secondary profiles", at("$tv/tv/Permissions.kt", "privileges[\"canAddProfiles\"]"))
        put("#Use mobile data", at("$ph/downloads/PhoneDownloads.kt", "{ mobile }"))
        put("#Delete by itself after watching", at("$ph/usage/StorageDesk.kt", "rule(me), me,"))
        put("#Limit for all downloads", at("$ph/downloads/PhoneDownloads.kt", "used, limitGigabytes)"))
        put("#Mobile data limit", at("$ph/usage/UsageDesk.kt", "limit.state("))
        put("#Hide row", home("look.hidden"))
    }

    /** Rows that do something without a field to read: they sign in, lead somewhere, or show what is. */
    private val noField = setOf(
        "#Add profile", "#Active sessions", "#Add a device", "#Recovery key", "#Sign out", "#Delete Loaf account", "#Stremio account",
        "#Installed addons", "#Add from URL", "look#preview", "#Downloads", "#Pictures", "#Lists and pages", "#Temporary files", "#Delete what I've watched", "#Mobile data", "#Wi-Fi",
        "#Version", "#Terms of Use", "#Privacy Policy", "#Acknowledgements",
        "trakt#", "trakt#export", "trakt#import", "simkl#", "anilist#", "mal#", "letterboxd#site", "letterboxd#address", "publicmetadb#",
    )

    private val catalog = SettingsCatalog(
        PhoneSettings({ JsonObject(emptyMap()) }, { JsonObject(emptyMap()) }) { },
        object : SettingsFacts {
            override val sharesStremio = true
            override fun connected(t: Tracker) = true
            override val publicMetaConnected = true
        },
    )

    @Test fun everyRowHasAReader() {
        val rows = catalog.pages.flatMap { p -> p.sections.flatMap { it.rows + it.places.orEmpty() } }
        val missing = rows.filterNot { it.control is Control.Lead && it.id.startsWith("go.") }.map { it.id.substringBefore('=') }.distinct()
            .filter { it !in noField && it !in readers && it.substringBefore('.') !in readers }
        assertEquals("rows nothing reads", emptyList<String>(), missing)
        assertTrue("${rows.size} rows", rows.size > 200)
    }

    @Test fun everyReaderStillReads() {
        val root = generateSequence(File("").absoluteFile) { it.parentFile }.first { File(it, "shared/src").isDirectory }
        val gone = readers.filterValues { at -> File(root, at.file).let { !it.isFile || at.says !in it.readText() } }.keys
        assertEquals("fields no longer read", emptySet<String>(), gone)
    }

    @Test fun aLockedTabIsNotThere() {
        assertEquals(PhoneTab.entries.toSet(), openTabs { false })
        assertEquals(PhoneTab.entries.toSet() - PhoneTab.Discover, openTabs { it == "discover" })
        assertEquals(PhoneTab.entries.toSet() - PhoneTab.Library, openTabs { it == "library" || it == "calendar" })
    }

    @Test fun aChildHasItsPageAndTheSearch() = assertEquals(setOf(PhoneTab.Home, PhoneTab.Search), openTabs(kid = true) { false })

    @Test fun surroundMixesDownToTwoWithoutClipping() {
        val six = twoOf(6)
        // Front left stays left, front right right, the centre is in both alike, the bass in neither.
        assertTrue(six[0] > 0f && six[1] == 0f && six[2] == 0f && six[3] > 0f)
        assertTrue(six[4] > 0f && six[4] == six[5])
        assertTrue(six[6] == 0f && six[7] == 0f)
        for (n in 1..8) {
            val m = twoOf(n)
            assertEquals(n * 2, m.size)
            for (side in 0..1) assertTrue("$n channels", (0 until n).sumOf { m[it * 2 + side].toDouble() } <= 1.0001)
        }
    }

    @Test fun theFreeListGivesACast() = runBlocking {
        val said = """{"credits":[
            {"category":"director","name":{"id":"nm1","displayName":"Dee"}},
            {"category":"ACTRESS","name":{"id":"nm2","displayName":"Ann","primaryImage":{"url":"https://i/a.jpg"}},"characters":["Jo"]},
            {"category":"actor","name":{"id":"nm2","displayName":"Ann"}},
            {"category":"self","name":{"id":"nm3","displayName":"Sam"}}]}"""
        val cast = ImdbFree.read(Json.parseToJsonElement(said).jsonObject)
        assertEquals(listOf("Ann", "Sam"), cast.map { it.name })
        assertEquals("Jo", cast[0].character)
        assertEquals("https://i/a.jpg", cast[0].photo)
        assertTrue(ImdbFree.cast({ error("not asked") }, "kitsu:1").isEmpty())
        assertTrue(ImdbFree.cast({ throw java.io.IOException("offline") }, "tt1").isEmpty())
    }
}
