import Foundation

/// The parts of someone's setup a back-up file can hold, in the order they are offered (backup.ts).
/// A key belongs to the first part one of whose beginnings it has.
public enum BackupSection: String, CaseIterable, Sendable {
    case homeLayout
    case settings
    case addons
    case profiles
    case sessions
    case apiKeys
    /// They are part of the settings, which are saved without them.
    case webhooks
    case watchlist
    case watchProgress
    case searchHistory
    case playerLayouts
    case iptv
    case iptvCredentials
    case feedDiscover
    case miscState
    case other

    public var label: String {
        switch self {
        case .homeLayout: trKey("Home layout")
        case .settings: trKey("Settings")
        case .addons: trKey("Addons")
        case .profiles: trKey("Profiles")
        case .sessions: trKey("Service sign-ins")
        case .apiKeys: trKey("API keys")
        case .webhooks: trKey("Webhook addresses")
        case .watchlist: trKey("Watchlist & favorites")
        case .watchProgress: trKey("Watch progress & history")
        case .searchHistory: trKey("Search history")
        case .playerLayouts: trKey("Player layouts & prefs")
        case .iptv: trKey("Live TV")
        case .iptvCredentials: trKey("Xtream credentials")
        case .feedDiscover: trKey("Feed & Discover")
        case .miscState: trKey("Onboarding & interface state")
        case .other: trKey("Cached lookups & misc")
        }
    }

    public var about: String {
        switch self {
        case .homeLayout: trKey("Home and detail view layout, page rows, pinned catalogs, and scroll memory.")
        case .settings: trKey("App settings and preferences, including parental controls.")
        case .addons: trKey("Your installed addons, their order, and which ones are disabled.")
        case .sessions: trKey("Your saved Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm and media server logins, and the Harbor account.")
        case .apiKeys: trKey("The keys and tokens typed into Settings: TMDB, debrid services, subtitles and the rest.")
        case .webhooks: trKey("Where your alerts go on Discord and Telegram.")
        case .watchlist: trKey("Your watchlist, local library, custom lists, collections, and favorites.")
        case .watchProgress: trKey("Resume positions, watched flags, playback history, and manual watch marks.")
        case .searchHistory: trKey("Your recent search queries.")
        case .playerLayouts: trKey("Player UI layout, volume, subtitle presets, and player preferences.")
        case .iptv: trKey("M3U URLs, favorites, the EPG guide style, and stats.")
        case .iptvCredentials: trKey("Usernames and passwords for Xtream playlists.")
        // Only ever in the current app's files.
        case .profiles, .feedDiscover: ""
        case .miscState: trKey("Onboarding flags, dismissed tips, reminders, the discovery queue, and watch party name.")
        case .other: trKey("Recomputable caches like IMDb/TMDB ID maps and award data, plus small UI flags.")
        }
    }

    /// Holds sign-ins or keys, which only go into a file sealed with a passphrase. An addon's address often has one in it.
    public var secret: Bool {
        switch self {
        case .addons, .sessions, .apiKeys, .webhooks, .iptvCredentials: true
        default: false
        }
    }

    /// What a file holds unless more is asked for.
    public static var usual: [BackupSection] { allCases.filter { !$0.secret } }

    private var beginnings: [String] {
        switch self {
        case .homeLayout: [
            "harbor.pageRows.", "harbor.pagecollrows.v1", "harbor.pinnedcatalogs.v1", "harbor.discover.libImported", "harbor.detailLayout",
            "harbor.library.tab", "harbor.library.hide-watched", "harbor.scroll.v1"
        ]
        case .settings: ["harbor.settings", "harbor.settingsNew.v1", "harbor.parental"]
        case .addons: ["harbor.installed-addons", "harbor.addons.", "harbor.addonOrder", "harbor.addonOrderBackups", "harbor.addon_origins.", "harbor.sa.v1."]
        case .profiles: ["harbor.profiles.v1", "harbor.profile.lastSelectAt", "harbor.pickerShown"]
        case .sessions: [
            "harbor.trakt.session.v1", "harbor.simkl.session.v1", "harbor.mal.session.v1", "harbor.anilist.session.v1", "harbor.letterboxd.session.v1",
            "harbor.nuvio.state", "harbor.theme-session", "harbor.lastfm.v1", "harbor.media-server.token.v1", "harbor.plex-auth.device.v1",
            "harbor.publicmetadb.session.v1", "harbor.sports.api-sports.v1", "harbor.tvdb.token.v1"
        ]
        case .apiKeys: ["harbor.settings-secrets.v1", "harbor.profile-keys.v1", "harbor.plugin.secret.v1"]
        case .watchlist: [
            "harbor.watchlist.", "harbor.localwatchlist.", "harbor.libowner.v1.", "harbor.localcw.", "harbor.favorites.", "harbor.charfavorites.",
            "harbor.library.local.v1", "harbor.library.local.removed.v1", "harbor.customlists", "harbor.collections"
        ]
        case .watchProgress: [
            "harbor.resume", "harbor.watchedFlag.v1", "harbor.watchedby.v1", "harbor.watchevents.v1", "harbor.moviewatched.v1",
            "harbor.moviewatched.at.v1", "harbor.manualwatched", "harbor.manualunwatched", "harbor.hiddenepisodes.v1", "harbor.lastseason.v1",
            "harbor.playback-history.v1"
        ]
        case .searchHistory: ["harbor.search.recent"]
        case .playerLayouts: ["harbor.player.", "harbor.sub.presets.v1"]
        case .iptv: ["harbor.iptv.", "harbor.guide.style"]
        case .webhooks, .iptvCredentials: []
        case .feedDiscover: ["harbor.feed", "harbor.discover."]
        case .miscState: [
            "harbor.onboarding", "harbor.hero-muted.v1", "harbor.hero-known-audio.v1", "harbor.surprise.recent.v1", "harbor.voyage.v1",
            "harbor.reminders.", "harbor.auto-download.v1", "harbor.queue.", "harbor.custom-hover.v1", "harbor.awardpacks.v1", "harbor.cw.dismissed",
            "harbor.advisory.ignored", "harbor.calendar.filtersOpen", "harbor.multiview.", "harbor.memoryHud.open", "harbor.webhook.lastTick",
            "harbor.relayBannerDismissed", "harbor.presence.status", "harbor.kids.learn.v1", "harbor.curfew.", "harbor.avatar-synced.",
            "harbor.libraryNameRepair.v1.", "harbor.together.name", "harbor.together.followHostExit"
        ]
        case .other: []
        }
    }

    /// The part a stored key belongs to. One that holds a sign-in or a key is placed first, whatever broader beginning it also has.
    public static func of(_ key: String) -> BackupSection {
        for s in allCases where s.secret && s.beginnings.contains(where: key.hasPrefix) { return s }
        return allCases.first { $0.beginnings.contains(where: key.hasPrefix) } ?? .other
    }
}
