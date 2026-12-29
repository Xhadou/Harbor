package app.harbor.tv

/**
 * Where one settings field is kept (layout-sync/settings-fields.ts on the Mac). The names are the
 * Mac's own, so every device reads what any of them wrote.
 */
enum class SettingScope {
    /** This device's: its hardware, its storage. Never sent. */
    Device,
    /** A key or token: sealed in the profile's vault. */
    Sealed,
    /** In a section of its own (`home`, `anime`, `nav`, `services`). */
    Section,
    /** An old build's tokens, or a record of one device's: read and written by nobody here. */
    LeftAlone,
    /** In the profile's plain `settings` document. */
    Synced;

    companion object {
        fun of(field: String): SettingScope = when (field) {
            in deviceFields -> Device
            in aloneFields -> LeftAlone
            in sealedFields -> Sealed
            in sectionFields -> Section
            else -> Synced
        }

        internal val sectionFields = setOf("homeRows", "animeRows", "navCustomization", "streaming")
        internal val aloneFields = setOf("traktAccessToken", "traktRefreshToken", "traktExpiresAt", "traktUsername")

        internal val sealedFields = setOf(
            "tmdbKey", "omdbKey", "rpdbKey", "fanartKey", "tvdbKey", "rdKey", "tbKey", "adKey", "pmKey", "dlKey", "traktClientSecret", "togetherCfToken",
            "seekrApiKey", "mdblistKey", "aiSearchKey", "aiGroqKey", "jinaKey", "keenableKey", "opensubtitlesApiKey", "theIntroDbKey", "jimakuToken",
            "subdlApiKey", "subsourceApiKey", "sportsApiKey", "customJs", "customHtml", "webhooks", "webhookRules", "iptvPlaylists", "togetherRelayUrl",
            "togetherCfAccountId",
        )

        internal val deviceFields = setOf(
            "uiScale", "serveWebUi", "remoteControlEnabled", "controllerSupportEnabled", "controllerBackgroundInput", "controllerDeadzone",
            "controllerCursorSpeed", "controllerCursor", "controllerCursorImage", "controllerCursorSize", "controllerCursorEnabled",
            "controllerCursorHideMs", "controllerKeyboardSize", "controllerRepeatMs", "controllerInitialDelayMs", "keepFullscreenOnExit",
            "fullscreenRestorePosition", "fullscreenMode", "playerEngine", "playerExternalMpv", "playerExternalMpvPath", "playerExternalMpvArgs",
            "pipBehavior", "pipOnLeave", "playerHdrToSdr", "playerMacEdr", "playerDisplayPanel", "playerMotionInterp", "playerAnime4k", "playerAnime4kAnimeOnly",
            "playerAnime4kIndicator", "playerAnime4kShaders", "playerAnime4kMode", "playerAnime4kTier", "playerAnime4kFolder", "playerAnime4kOverride",
            "playerShaders", "playerMpvEmbed", "mpvExtraOptions", "mpvQuality", "mpvHwdec", "mpvRenderer", "uiGraphicsBackend", "mpvForceYuv420p",
            "mpvBufferBoost", "mpvBufferSize", "mpvTweaks", "playerSvp", "svpVpyPath", "svpScope", "svpTargetFps", "audioDevice", "bandwidthMbps",
            "stremioServerTranscode", "directTorrentStream", "torrentsDisabled", "torrentFullDownload", "keepStreamDownloadsInBackground",
            "deferTorrentEngine", "p2pAutoConsent", "streamCacheRetentionHours", "streamCacheMaxGb", "deleteWatchedDownloads", "streamCacheDir",
            "playbackCacheDir", "remoteStreamServerUrl", "remoteStreamServerStrict", "castAlwaysTranscode", "downloadDir", "localSubtitleFolder",
            "downloadCreateFolders", "localPlaybackMode", "localMinFileSizeMb", "localAutoScan", "localScanMode", "preferredMediaServerId",
            "customFonts", "customAppIcon", "closeToTray", "trayAlwaysOnTop", "pauseMinimized", "pauseUnfocused", "dragAnywhere", "sidebarCollapsed",
            "tvNavigation", "playerTvNavigation", "bigPictureAutoStart", "bigPictureOverscan", "betaUpdates", "defaultProfileId",
            "nuvioDefaultProfileId", "nuvioSecondaryPrivileges",
        )
    }
}

/**
 * The keys Settings has a field for, each taken from the primary or the profile's own
 * (profile-sync/profile-keys.ts KEY_FIELDS).
 */
val keyFields: List<String> = listOf(
    "tmdbKey", "omdbKey", "tvdbKey", "mdblistKey", "fanartKey", "rpdbKey", "rdKey", "tbKey", "adKey", "pmKey", "dlKey", "aiSearchKey",
    "aiGroqKey", "keenableKey", "jinaKey", "theIntroDbKey", "seekrApiKey", "opensubtitlesApiKey", "subdlApiKey", "subsourceApiKey",
)
