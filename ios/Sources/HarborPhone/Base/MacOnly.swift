import HarborKit
import SwiftUI

// What the shared files (Shared/) name and a phone has no use for: the Dock, the menu bar, windows, the
// pointer and the arrow keys. Each stands here with just what those files ask of it, and does nothing.

@MainActor public final class DockDesk {
    init(app: AppModel) {}
    func start() {}
    func finish() {}
}

@MainActor public final class MenuBarDesk { init(app: AppModel) {} }

@MainActor final class FullScreen {
    static let shared = FullScreen()
    func playerClosed() {}
}

/// The Mac's interface sounds. A phone answers a touch with its own (Haptics).
/// The phone's own sound menu says where sound goes.
@MainActor final class SoundOutputs {
    static let shared = SoundOutputs()
    func follow(_ settings: JSON.Object?) {}
    func lead(_ player: Player) {}
}

@MainActor final class SoundDesk {
    static let shared = SoundDesk()
    var inPlayer: () -> Bool = { false }
    func follow(_ settings: JSON.Object?) {}
}

/// The player small over a page. On the phone that is the system's own picture in picture.
@MainActor @Observable final class PlayerDock { var on = false }

/// Which card has the pointer or the arrow keys.
@MainActor final class CardNav {
    struct Line {
        var row: String
        var items: [String]
        var columns: Int?
    }
    static func rest(within limit: Duration) async {}
    func set(_ id: CardID?) {}
}

@MainActor final class SpotKeys {
    let lit: String? = nil, stepped = false, used = false
    func set(_ id: String?) {}
    func has(_ id: String) -> Bool { false }
}

@MainActor final class EpisodePeek { func close() {} }

enum LayoutStage { struct Opened {} }
final class AboutPage {}

/// The colours over the top of the addons' directory.
enum AddonGlow {
    static let most = 0
    static func paint(_ logos: [(image: CGImage, seed: Int)]) -> CGImage? { nil }
}

// MARK: Left out of the phone app: Live TV, Sports, and files on this device

public enum SportsScreen: Hashable, Sendable {}

@MainActor final class SportsDesk {
    final class Model {
        func refresh() {}
        func open(reminder: String) {}
    }
    let model: Model? = nil, isOffered = false
    func check() {}
}

@MainActor final class LiveModel {
    final class Films {
        func keep(_ id: String, ms: Int, of: Int) {}
        func episode(_ title: String, _ video: String) -> PlaybackRequest? { nil }
    }
    let films = Films()
    let playlist: LivePlaylist? = nil, guide: GuideMatch? = nil, favoriteIds: Set<String> = []
    func reload() {}
    func appear() {}
    func disappear() {}
    func search(_ query: String) async -> [ChannelHit] { [] }
}

@MainActor final class LiveBrowse {}

@MainActor final class LiveDesk {
    func accountRead() {}
    func quit() async {}
    func forget(_ ids: Set<String>) async {}
}

@MainActor @Observable final class LocalFiles {
    struct Group { let ref: TitleRef }
    struct Places { let places: [String: LocalPlaces.Place] = [:] }
    var library = LocalLibrary()
    let groups: [Group] = [], revision = 0, places = Places()
    @ObservationIgnored let saving: Task<Void, Never>? = nil
    init(store: any Store, file: URL) {}
    func use(_ profile: String?) {}
    func place(_ id: String, offsetMs: Int, durationMs: Int) {}
}

extension PlaybackRequest { mutating func take(_ f: LocalFile) {} }

// MARK: Shapes of the Mac's look that the shared rules name

extension Theme { static let cardRadius: CGFloat = card }

struct CardEffects: Equatable { var dims = false, dock = false, dockSeconds = 0.0 }

enum CardSizes { static let words: CGFloat = 40 }

/// How wide a title's artwork is fetched before its page opens.
enum TitleView { static let backdropWidth: CGFloat = 640 }

/// One of a long list; the phone picks from it on a page of its own.
enum PickPill<Value: Hashable> {
    struct Option: Identifiable {
        var value: Value
        var label: String
        var note: String?
        var logo: String?
        var count: Int?
        var mark: String?
        var id: Value { value }
    }
}

/// Avatar packs are brought in on a Mac; the phone picks from the pictures that come with the app.
enum AvatarShelf { struct Item: Hashable { let id: String; var name: String } }

extension AppModel {
    /// Forward is the Mac's: a phone's pages have only a way back.
    var canGoForward: Bool { false }
    var docked: Bool { false }
    func place(docked: Bool) {}
    func openFromSidebar(_ page: Page) { open(page) }
    func keepSportsKey(_ p: Profile, _ typed: String) async -> Bool { false }
}
