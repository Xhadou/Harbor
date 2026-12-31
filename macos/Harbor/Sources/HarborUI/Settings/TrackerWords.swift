import HarborKit

// What a tracker's page says of it: before it is connected, once it is, and when it is taken away.

extension Tracker {
    var about: String {
        switch self {
        case .trakt: trKey("Track what you watch, bring in your watchlist, and see recommendations on Home. Connect with a short code at trakt.tv.")
        case .simkl: trKey("Keep your movie, show, and anime lists in sync. Connect with a short code to update Simkl as you watch.")
        case .mal: trKey("Bring your anime list into Loaf and update your episode count as you watch. Your existing progress is kept.")
        case .aniList: trKey("Browse your anime lists in Loaf and update your episode progress as you watch. Sign in to AniList to connect.")
        }
    }

    var works: String {
        switch self {
        case .trakt: trKey("Loaf scrobbles your playback to Trakt and keeps your watchlist in sync.")
        case .simkl: trKey("Loaf will mark what you finish as watched on Simkl and sync your plan-to-watch list.")
        case .mal: trKey("Loaf keeps your MyAnimeList watch progress in sync.")
        case .aniList: trKey("Loaf shows your AniList lists on the Anime page and keeps your progress in sync.")
        }
    }

    var leaving: String {
        switch self {
        case .trakt: trKey("Disconnect Trakt? Scrobbles and syncs will stop until you reconnect.")
        case .simkl: trKey("Disconnect Simkl? Syncing will stop until you reconnect.")
        case .mal: trKey("Disconnect MyAnimeList? Your progress will stop syncing until you reconnect.")
        case .aniList: trKey("Disconnect AniList? Your lists will stop showing on the Anime page until you reconnect.")
        }
    }
}
