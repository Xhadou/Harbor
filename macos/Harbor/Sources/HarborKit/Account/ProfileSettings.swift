import Foundation

// A profile's settings as the Mac keeps them (ProfileSettings.kt): the plain `settings` document,
// with the Mac's field names, written whole so the Mac takes it as it takes one from another Mac.
// A profile that has none yet (one made on a TV, an owner without a Mac) starts from what the
// primary uses, else the Mac's defaults.

/// Where a profile's plain settings are read and written.
public protocol ProfileSettingsStore: Sendable {
    func read(_ syncId: String) async -> JSON.Object?
    /// Applies `changes` (nil removes a field) and saves; false if it couldn't be saved.
    func write(_ syncId: String, _ changes: [String: JSON?]) async -> Bool
}

/// `doc` with `changes` made: a nil removes the field, every other field stays as it came.
public func applied(_ doc: JSON.Object, _ changes: [String: JSON?]) -> JSON.Object {
    var next = doc
    for (k, v) in changes.sorted(by: { $0.key < $1.key }) { next[k] = v }
    return next
}

public actor VaultProfileSettings: ProfileSettingsStore {
    private let vault: Vault
    /// The primary profile's syncId, whose settings a profile without its own starts from.
    private let primary: @Sendable () -> String?
    /// Where the document for `deviceProfile` is kept.
    private let local: Store?
    private static let localKey = "settings.device"

    /// Changes shown at once while they are on their way, per profile, each with the write that set it.
    private var waiting: [String: [String: (write: Int, value: JSON?)]] = [:]
    private var writesMade = 0
    /// One write at a time, in the order they were asked for.
    private var tail: Task<Void, Never>?

    public init(vault: Vault, primary: @escaping @Sendable () -> String? = { nil }, local: Store? = nil) {
        self.vault = vault
        self.primary = primary
        self.local = local
    }

    public func read(_ syncId: String) async -> JSON.Object? {
        let stored = await stored(syncId)
        guard let shown = waiting[syncId] else { return stored }
        let base: JSON.Object
        if let stored { base = stored } else { base = await seed(syncId) }
        return applied(base, shown.mapValues(\.value))
    }

    public func write(_ syncId: String, _ changes: [String: JSON?]) async -> Bool {
        writesMade += 1
        let me = writesMade
        var shown = waiting[syncId] ?? [:]
        for (k, v) in changes { shown[k] = (me, v) }
        waiting[syncId] = shown
        let previous = tail
        let work = Task { () -> Bool in
            await previous?.value
            return await self.save(syncId, changes)
        }
        tail = Task { _ = await work.value }
        let saved = await work.value
        // What a later change set again stays shown until that one is through.
        var left = waiting[syncId] ?? [:]
        for (k, v) in left where v.write == me { left[k] = nil }
        waiting[syncId] = left.isEmpty ? nil : left
        return saved
    }

    private func save(_ syncId: String, _ changes: [String: JSON?]) async -> Bool {
        if syncId == deviceProfile {
            guard let local else { return false }
            let next = applied(await stored(syncId) ?? macDefaultSettings, changes)
            local.set(JSON.object(next).serialized, for: Self.localKey)
            return true
        }
        let seeded = await seed(syncId)
        do {
            return try await vault.writeSettings(syncId, seed: { seeded }, change: { applied($0, changes) })
        } catch {
            Log.account.warning("settings not saved: \(Log.kind(error), privacy: .public)")
            return false
        }
    }

    private func stored(_ syncId: String) async -> JSON.Object? {
        if syncId == deviceProfile { return local?.string(Self.localKey).flatMap { try? JSON(parsing: $0) }?.object }
        return await vault.settings(syncId)
    }

    /// Where a profile without a document starts: the primary's, else the Mac's defaults.
    private func seed(_ syncId: String) async -> JSON.Object {
        if let p = primary(), p != syncId, let theirs = await vault.settings(p) { return theirs }
        return macDefaultSettings
    }

    /// Settings chosen before this device had an account go to `main`, unless it has settings already.
    public func giveDeviceSettingsTo(_ main: String) async {
        guard let local, let chosen = await stored(deviceProfile) else { return }
        var changes: [String: JSON?] = [:]
        for (k, v) in chosen where macDefaultSettings[k] != v { changes[k] = v }
        if await vault.settings(main) == nil, !changes.isEmpty, !(await write(main, changes)) { return }
        local.remove(Self.localKey)
    }
}

/// The Mac's default for every setting the `settings` document carries: settings/defaults.ts, less
/// what layout-sync/settings-fields.ts keeps out of it (a machine's own, keys, own sections). The
/// same as the TV app's MacDefaults; to be made again when the Mac adds a setting.
public let macDefaultSettings: JSON.Object = try! JSON(parsing: macDefaultsText).object!

private let macDefaultsText = #"""
{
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
    }
"""#
