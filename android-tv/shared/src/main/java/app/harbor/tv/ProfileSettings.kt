package app.harbor.tv

import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject

/*
 * A profile's settings as its Mac keeps them: the plain `settings` document, with the Mac's field
 * names, written whole so the Mac takes it as it takes one from another Mac. A profile that has
 * none yet (one made on a TV, an owner without a Mac) starts from what the primary uses, else the
 * Mac's defaults.
 */

/** What a TV kept its choices under before Harbor needed an account; the main profile takes them (DeviceOwner.kt). */
internal const val DEVICE_PROFILE = "device"

class VaultProfileSettings(
    private val vault: Vault,
    /** The primary profile's syncId, whose settings a profile without its own starts from. */
    private val primary: () -> String? = { null },
    /** Where the document for [DEVICE_PROFILE] is kept. */
    private val local: SharedPreferences? = null,
) : ProfileSettingsStore {
    /** Bumped on every change, so what reads the settings redraws. */
    private var rev by mutableIntStateOf(0)

    /** Changes shown at once while they are on their way, per profile. */
    private val waiting = HashMap<String, Map<String, JsonElement?>>()
    /** The change that set each field last, per profile and field. */
    private val latest = HashMap<Pair<String, String>, Map<String, JsonElement?>>()
    private val writes = Mutex()

    override fun read(syncId: String): JsonObject? {
        rev
        val stored = stored(syncId)
        val shown = synchronized(waiting) { waiting[syncId] } ?: return stored
        return applied(stored ?: seed(syncId), shown)
    }

    override suspend fun write(syncId: String, changes: Map<String, JsonElement?>): Boolean {
        chosen(listOf(syncId), changes)
        return save(syncId, changes)
    }

    override fun chosen(ids: List<String>, changes: Map<String, JsonElement?>) =
        synchronized(waiting) { for (id in ids) for (field in changes.keys) latest[id to field] = changes }

    override suspend fun writeChosen(syncId: String, changes: Map<String, JsonElement?>): Boolean {
        val left = synchronized(waiting) { changes.filterKeys { latest[syncId to it] === changes } }
        return left.isEmpty() || save(syncId, left)
    }

    private suspend fun save(syncId: String, changes: Map<String, JsonElement?>): Boolean {
        synchronized(waiting) { waiting[syncId] = waiting[syncId].orEmpty() + changes }
        rev++
        try {
            return writes.withLock {
                if (syncId == DEVICE_PROFILE) {
                    val prefs = local ?: return@withLock false
                    val next = applied(stored(syncId) ?: MacDefaults.settings, changes)
                    prefs.edit().putString(LOCAL, next.toString()).apply()
                    true
                } else {
                    vault.writeSettings(syncId, { seed(syncId) }) { applied(it, changes) }
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            android.util.Log.w("HarborTV", "settings not saved: ${(e as? HarborException)?.let { "${it.status} ${it.code}" } ?: e.javaClass.simpleName}: ${e.message}")
            return false
        } finally {
            // What a later change set again stays shown until that one is through.
            synchronized(waiting) {
                val left = waiting[syncId].orEmpty().filter { (k, v) -> !changes.containsKey(k) || changes[k] !== v }
                if (left.isEmpty()) waiting.remove(syncId) else waiting[syncId] = left
            }
            rev++
        }
    }

    private fun stored(syncId: String): JsonObject? =
        if (syncId == DEVICE_PROFILE) local?.getString(LOCAL, null)?.let { runCatching { Parser.parseToJsonElement(it).jsonObject }.getOrNull() }
        else vault.settings(syncId)

    /** Where a profile without a document starts: what it was using, the primary's, else the Mac's defaults. */
    private fun seed(syncId: String): JsonObject =
        primary()?.takeIf { it != syncId }?.let { vault.settings(it) } ?: MacDefaults.settings

    /** Settings chosen before this TV had an account go to `main`, unless it has settings already. */
    suspend fun giveDeviceSettingsTo(main: String) {
        val prefs = local ?: return
        val chosen = stored(DEVICE_PROFILE) ?: return
        val changes = chosen.filter { (k, v) -> MacDefaults.settings[k] != v }
        if (vault.settings(main) == null && changes.isNotEmpty() && !write(main, changes)) return
        prefs.edit().remove(LOCAL).apply()
    }

    private companion object { const val LOCAL = "settings.device" }
}

/** [doc] with [changes] made: a null removes the field, every other field stays as it came. */
internal fun applied(doc: JsonObject, changes: Map<String, JsonElement?>): JsonObject {
    val next = doc.toMutableMap()
    changes.forEach { (k, v) -> if (v == null) next.remove(k) else next[k] = v }
    return JsonObject(next)
}

/**
 * A change made in Settings: saved to the profile and to those it shares its settings with
 * ([settingsSharers]), and this TV's own choice for it let go (one made in the player, say), so the
 * saved value is the one in use.
 */
internal suspend fun saveSetting(
    store: ProfileSettingsStore, tv: TvSettings, profile: String, changes: Map<String, JsonElement?>, among: List<TvProfile> = emptyList(),
): Boolean {
    val all = settingsSharers(among, profile)
    all.forEach { id -> changes.keys.forEach { tv.followProfile(id, it) } }
    return saveForAll(store, all, changes)
}

/**
 * Saves [changes] for the first of [ids], then for the others; one it couldn't be saved for is tried
 * once more, alone. A field chosen again meanwhile is left to that choice. False as soon as it can't
 * be saved for the first: the others then stay as they are.
 */
internal suspend fun saveForAll(store: ProfileSettingsStore, ids: List<String>, changes: Map<String, JsonElement?>): Boolean {
    val first = ids.first()
    store.chosen(ids, changes)
    if (!store.writeChosen(first, changes) && !store.writeChosen(first, changes)) return false
    ids.drop(1).filterNot { store.writeChosen(it, changes) }.filterNot { store.writeChosen(it, changes) }
        .forEach { _ -> android.util.Log.w("HarborTV", "settings not shared with a profile") }
    return true
}

/**
 * The Mac's default for every setting the `settings` document carries: settings/defaults.ts, less
 * what layout-sync/settings-fields.ts keeps out of it (a machine's own, keys, own sections). Made
 * from those files with pickKnownSettings(DEFAULT, DEFAULT, isPlainSyncedSetting); to be made
 * again when the Mac adds a setting.
 */
internal object MacDefaults {
    val settings: JsonObject by lazy { Parser.parseToJsonElement(JSON).jsonObject }

    private const val JSON = """{
        "tvCardOptions":{"showImdbBadge":true,"showTmdbBadge":false,"showRtBadge":true,"showPopcornBadge":false,"showMalBadge":true,"animeCardRating":"mal","showMetacriticBadge":false,"showLetterboxdBadge":false,"showMdblistBadge":false,"showTraktBadge":false,"showSimklBadge":true,"scaleScoreStack":true,"showDubBadge":true,"showCardBadges":true,"cardAwardDisplay":"badge","top10Ribbon":false,"top10RibbonSide":"right","badgePlacement":"bottom","watchlistBadge":"topEnd","showLocalLibraryBadge":true,"showWatchedBadge":true},
        "accountProvider":"stremio","soundTheme":"none","sfxVolume":50,"playerVolumeSfx":false,"blurComments":false,"blurEpisodes":false,
        "imdbApiFallback":true,"region":"US","preferredLanguages":["English"],"requirePreferredLanguage":false,"showImdbBadge":true,
        "showSubtitleIndicator":true,"showTmdbBadge":false,"showRtBadge":true,"showMalBadge":true,"animeCardRating":"mal",
        "showMetacriticBadge":false,"showLetterboxdBadge":false,"showMdblistBadge":false,"showTraktBadge":false,"showDetailRatings":true,
        "showImdbDetail":true,"showTmdbDetail":true,"showMalDetail":true,"showRtDetail":true,"showRtAudienceDetail":true,"showLetterboxdDetail":true,
        "showMetacriticDetail":true,"showTraktDetail":true,"showMdblistDetail":true,"showTraktComments":false,"showSimklBadge":true,
        "showSimklDetail":true,"showDubBadge":true,"simklEnableUserRatings":true,
        "simklGranularFilters":{"movies":{"plantowatch":true},"shows":{"watching":true,"plantowatch":true},"anime":{"watching":true,"plantowatch":true}},
        "cardBadgeLimit":3,"showQualityBadge":true,"qualityBadgeStyle":"bar","showCardBadges":true,"homeLanguages":[],"posterScale":1,
        "posterRadius":12,"posterEffect":"off","posterQuality":"high","liquidGlass":false,"defaultLiquidGlassBlur":8,"defaultLiquidGlassTint":20,
        "experimentalLiquidGlassEnabled":false,"experimentalLiquidGlassOpacity":25,"posterBackdropExpansion":false,"posterFocusedCard":false,
        "posterDockMagnification":false,"posterDockTransitionMs":760,"top10Ribbon":false,"top10RibbonSide":"right","cardAwardDisplay":"badge",
        "awardTabPosition":"above","rowTitleScale":1,"cardTitleScale":1,"playerTitleScale":1,"playerTitleSeriesFirst":false,"playerTitleLogo":false,
        "trailerQuality":"auto","autoplayTrailerQuality":"auto","detailTrailerAutoplay":false,"heroBackdropCarousel":false,
        "detailTrailerAudio":false,"heroShadow":100,"heroFull":false,"heroFullQuality":true,"heroFeed":"trending","heroTrailers":false,
        "heroTrailerAudio":false,"navIconAnimations":true,"bigPicturePlayerUi":"tenFoot","resumePrompt":false,"resumePlayback":true,
        "contentAdvisoryToast":false,"contentAdvisoryTheme":"monochrome","contentAdvisoryShowIgnore":true,"playerVolumeHud":true,
        "playerVolumeHudPosition":"top","customPlaybackSpeeds":[],"customSleepMinutes":[],"defaultPlaybackSpeed":1,"navbarSleepTimer":false,
        "badgePlacement":"bottom","watchlistBadge":"topEnd","showWatchedButton":true,"showPopcornBadge":false,"episodeLayout":"list",
        "episodeCardScale":1,"episodeSort":"oldest","showEpisodeRating":true,"showEpisodeDescription":true,"episodeHiding":false,
        "hdEpisodeImages":true,"episodeArcGroups":false,"episodeOrderProvider":"tvdb","tvdbSeasonType":"aired","tvdbOrderPanel":true,
        "tvdbSeasonExplorer":true,"tvdbPin":"","harborAvatar":null,"harborColor":"#7dd3fc","anilistAutoSync":true,"malAutoSync":true,
        "anilistCountRewatches":true,"malCountRewatches":true,"anilistBlurComments":false,"showAnilistComments":false,"useAnilistAvatar":false,
        "useTraktAvatar":false,"useSimklAvatar":false,"useMalAvatar":false,"traktClientId":"","showAdultAddons":false,"togetherCfDeployed":false,
        "togetherShareCursors":true,"togetherGuestsPick":false,"discordRichPresence":false,"discordHideTitle":false,"discordShowWhenPaused":true,
        "discordShowWhenBrowsing":true,"discordShowPoster":true,"discordShowTimestamp":true,"discordShowPartyJoin":false,"playerShellId":"default",
        "playerChromeTheme":"auto","playerMenuBlack":false,"playerScreenLockEnabled":false,"seekPreviewEnabled":true,"instantPlay":true,
        "instantPlaybackPreparation":false,"autoNextStreamOnStall":false,"autoNextStreamOnStallSec":10,"seasonSourceLock":false,
        "rememberLastStream":true,"keepSourceNextEpisode":true,"autoPreDownloadNextEpisode":false,"autoPreDownloadNotifications":true,
        "autoPreDownloadNextEpisodeEnabledAt":0,"playerP2pChip":true,"showQualityInfo":false,"streamMode":"both","queueDrivesNav":true,
        "preferredSubLangs":["English"],"preferredAudioLangs":["English","Japanese"],"subFontSize":32,"subFontColor":"#FFFFFF",
        "subBorderColor":"#000000","subBorderSize":0,"subMarginY":12,"subAlignX":"center","subAssOverride":"no","subAssNormalizeSize":false,
        "subStyle":"shadow","subFontFamily":"inter","subBold":false,"subBoxOpacity":0.6,"subBoxColor":"#000000","subOpacity":1,"subLineSpacing":0,
        "subProvidersEnabled":{"wyzie":false,"opensubtitles":true,"jimaku":false,"addons":true,"subdl":false,"subsource":false},
        "subOffsetIndicatorEnabled":true,"subOffsetIndicatorPosition":"bottom","subOffsetIndicatorSize":"medium","subShowInPip":true,
        "subLiftAboveControls":true,"subHideSdh":false,"secondarySubLang":"","subSecondaryPlacement":"top","subSecondaryScale":0.85,
        "subtitleAutoSync":false,"autoSyncApplyStructural":false,"autoSyncDrift":false,"subtitleAutoSyncAsr":true,
        "subtitleAutoSyncEngine":"automatic","subtitleMoonshineLanguage":"auto","subtitleAutoSyncPivot":false,"subtitleAutoSyncCrowd":true,
        "communitySyncUrl":"","communitySyncOptOut":false,"subtitlesOffByDefault":false,"preferEmbeddedSubs":false,"subtitleAutoUpgrade":false,
        "subtitlePreselect":false,"autoSkipIntro":false,"autoSkipRecap":false,"autoSkipOutro":false,"autoSkipAd":false,"showSkipButton":true,
        "skipButtonHideSec":0,"trackBlockWords":["commentary"],"forcedSubsWhenNativeAudio":false,"tmdbLanguage":"",
        "tmdbImageLangs":["English","Original"],"nfoPosterSize":"w500","nfoBackdropSize":"w1280","nfoLogoSize":"w500","showLocalLibraryBadge":true,
        "showWatchedBadge":true,"playbackSourcePreference":"online","catalogsPinned":[],"catalogsHidden":[],"posterBaseUrl":"",
        "hidePosterTitles":false,"hoverPreviewEnabled":false,"cardPreviews":true,"hoverPreviewPlacement":"over","cardHoverStyle":"default",
        "rowCardStyle":"poster","tvCardLogoPos":"bottomStart","scrollUpTrailer":false,"cardHoverShine":false,"customHoverId":"","aiSearchModel":"",
        "aiSearchProvider":"openrouter","aiWebSearch":false,"aiWebSource":"jina","mpvDownmixStereo":false,"volumeBoostMax":2,"seekBackStepSec":10,
        "seekForwardStepSec":10,"seekBackStepShortSec":3,"seekForwardStepShortSec":3,"shareWatchPresence":false,"playerEscExitsFullscreen":true,
        "playerConfirmLeave":true,"bigPictureButton":true,"bigPictureSound":"cinematic","bigPictureMosaic":true,"bigPictureBackdropZoom":true,
        "tabHotkeys":true,"audioNormalize":false,"audioProfile":"off","nextEpisodeLeadSec":-1,"endScreenLeadSec":-1,"endScreenCountdownSec":15,
        "endScreenOnZero":"close","autoPlayNextEpisode":true,"animeWatchedThreshold":null,"nonAnimeWatchedThreshold":null,"stillWatching":false,"stillWatchingAfter":3,"keyboardPauseShowsControls":true,
        "hideWatchedInCatalogs":false,"hideWatchedInHero":false,"hideWatchedInMoreLikeThis":false,"moreLikeThisOnAiringSeries":false,
        "hideUnreleased":false,"localEpisodeSortDesc":false,"localReviewDismissedCount":0,"smoothScroll":false,"externalContinueWatching":false,
        "cwSources":{"library":true,"trakt":false,"simkl":false,"local":true,"publicmetadb":false},"cwClearProviderProgress":false,
        "showPlaylistsTab":false,"skipProfileScreen":false,"profilePromptInterval":"launch","sportsLeagues":[],"sportsShowOdds":false,
        "sportsWithoutProvider":false,"hideSpoilers":false,"spoilerHideThumbnails":true,"spoilerHideTitles":true,"spoilerHideDescriptions":true,
        "spoilerSkipNext":true,"streamBackdropBlur":true,"hideContent":{"anime":false,"sports":false,"adult":true},"customLogoMark":"",
        "customLogoWordmark":"","homeMode":"harbor","classicCatalogSource":"all","nuvioAddonMode":"separate","homeShowAllAddonRows":false,
        "homeNewEpisodes":false,"libraryBookmarkedOnly":true,"librarySort":"recent","addonOnlyMetadata":false,"metadataAddonOrder":[],
        "metadataSources":{},"metadataSourceLabels":false,"searchTmdbTopMatch":true,"cinemetaEnabled":true,"animeOnlyInAnimeRoom":true,
        "animeCwEnd":"hide","cwAdvanceNext":true,"cwHideCaughtUp":true,"cwPlayUnreleased":true,"fullscreenClockEnabled":false,
        "fullscreenClockFormat":"system","fullscreenClockStyle":"glass","fullscreenClockShowSeconds":false,"fullscreenClockShowEndTime":true,
        "fullscreenClockWindowed":false,"fullscreenClockSizePx":13,"topbarScrollBlur":false,"topbarAppearance":"transparent",
        "resumeDetailScroll":true,"pluginsEnabled":true,"pluginsOutsideTab":false,"pluginsGroupByRepo":false,"pluginsAutoCheck":true,
        "pluginsBackground":false,"pluginsPosterLanguages":false,"pluginsPosterQuality":false,"cwPerProfile":false,"libraryPerProfile":true,
        "profileEntrySound":true,"cwSnapshotRetentionDays":30,"cwSnapshotFullQuality":false,"cwPreferEpisodeStill":false,
        "streamFilterLevel":"strict","animePreferImdbStreams":true,"blockTrackers":true,"hotkeys":{},"animeFavoriteGenres":[],
        "animeExcludeOrigins":["CN"],"animeHideWatchedPicks":true,"animePicksDismissedAt":0,"animeAnilistRowsHidden":[],"animeMalRowsHidden":[],
        "addonTimeoutSec":30,"profileAudio":"auto","anilistSyncIndicator":true,"malSyncIndicator":true,"syncIndicatorPosition":"top-right",
        "pickerLayout":"stremio","streamSort":"addon","sourceSort":"default","streamPriority":[],"fullStreamDescription":true,
        "pickerShowFilename":false,"pickerRefreshNextToBack":false,"customStreamFilters":[],"activeStreamFilterId":null,"seekBarStyle":"flat",
        "seekBarHeight":6,"seekBarColor":"","seekBarImage":"","seekBarFill":true,"seekBarChapters":false,"seekBarFillOpacity":0.35,
        "seekDotShape":"circle","seekDotHover":true,"seekDotSize":16,"seekDotImage":"","customCss":"","calendarSource":"library",
        "simklHomeRailsEnabled":false,"simklUpNextRailEnabled":false,"simklTrendingRailEnabled":false,"simklScrobbleEnabled":true,
        "animeTitleLanguage":"english","publicmetadbScrobbleEnabled":true,"weekStartsMonday":false,"calendarPosterSize":"default",
        "customCalendar":{"trackedPeople":[],"includeTraktWatchlist":false,"includeTraktAnticipated":false,"genres":[],"watchProviders":[],"originCountries":[],"mediaTypes":{"movie":true,"tv":true,"anime":true}},
        "stremioDeeplinkInstall":true,"iptvLiveContainer":"ts","iptvForceProxy":false,"iptvEpgOffsetHours":0,"wrappedButton":true,
        "libraryHero":false,"libraryHiddenTabs":[],"feedLocaleBias":true,"uiLanguage":"en","arabicWelcomeSeen":false,"cropMode":"fit",
        "customLists":[],"libraryGroups":[],"libraryGroupSections":[],"pauseListStatusOnPause":false,"translateTitles":true,
        "translateDescriptions":true,
        "letterboxd":{"enabled":false,"mode":"public","username":"","encodedConfig":"","selectedCatalogs":["letterboxd-watchlist","letterboxd-liked","letterboxd-popular","letterboxd-top250"],"hiddenCatalogs":[],"catalogOrder":[],"showRatingsOnPosters":true,"listRefs":[]},
        "adSkipEnabled":false,"adReportAlwaysShow":false,"adReportFirstSeen":false,"xrayEnabled":false,"xrayLiveScan":true
    }"""
}
