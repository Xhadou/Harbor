import Foundation

/// Where one settings field is kept (layout-sync/settings-fields.ts on the current app). The names
/// are the current app's own, so every device reads what any of them wrote.
public enum SettingScope: Sendable {
    /// This machine's: its window, its hardware, its paths. Never sent.
    case device
    /// A key or token: sealed in the profile's vault.
    case sealed
    /// In a section of its own (`home`, `anime`, `nav`, `services`).
    case section
    /// An old build's tokens, or a record of this device's: read and written by nobody here.
    case leftAlone
    /// In the profile's plain `settings` document.
    case synced

    public static func of(_ field: String) -> SettingScope {
        if deviceFields.contains(field) { return .device }
        if aloneFields.contains(field) { return .leftAlone }
        if sealedFields.contains(field) { return .sealed }
        if sectionFields.contains(field) { return .section }
        return .synced
    }

    static let sectionFields: Set<String> = ["homeRows", "animeRows", "navCustomization", "streaming"]
    static let aloneFields: Set<String> = ["traktAccessToken", "traktRefreshToken", "traktExpiresAt", "traktUsername"]

    static let sealedFields: Set<String> = [
        "tmdbKey", "omdbKey", "rpdbKey", "fanartKey", "tvdbKey", "rdKey", "tbKey", "adKey", "pmKey", "dlKey", "traktClientSecret", "togetherCfToken",
        "seekrApiKey", "mdblistKey", "aiSearchKey", "aiGroqKey", "jinaKey", "keenableKey", "opensubtitlesApiKey", "theIntroDbKey", "jimakuToken",
        "subdlApiKey", "subsourceApiKey", "sportsApiKey", "customJs", "customHtml", "webhooks", "webhookRules", "iptvPlaylists", "togetherRelayUrl",
        "togetherCfAccountId"
    ]

    static let deviceFields: Set<String> = [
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
        "nuvioDefaultProfileId", "nuvioSecondaryPrivileges"
    ]
}

/// The keys Settings has a field for, each taken from the primary or the profile's own
/// (profile-sync/profile-keys.ts KEY_FIELDS).
public let keyFields: [String] = [
        "tmdbKey", "omdbKey", "tvdbKey", "mdblistKey", "fanartKey", "rpdbKey", "rdKey", "tbKey", "adKey", "pmKey", "dlKey", "aiSearchKey",
        "aiGroqKey", "keenableKey", "jinaKey", "theIntroDbKey", "seekrApiKey", "opensubtitlesApiKey", "subdlApiKey", "subsourceApiKey"
]
