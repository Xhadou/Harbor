import AppKit

// JSON payloads pushed from the web app through Rust. Field names are the
// camelCase keys the TypeScript bridges send.

struct SidebarItem: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var title: String
    var symbol: String
    /// Id of the `SidebarSection` this row belongs to.
    var section: String
    var active: Bool
    var gated: Bool
    var badge: Int?

    /// SF Symbol names vary by OS release; an unknown one would render blank.
    static func resolvedSymbol(for name: String) -> String {
        if name == AnimeIcon.symbolName { return name }
        return NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
            ? name : "circle"
    }
}

struct SidebarSection: Codable, Equatable, Sendable {
    var id: String
    /// Small heading above the group; nil for the first, unlabelled group.
    var title: String?
}

struct SidebarAccount: Codable, Equatable, Sendable {
    var name: String
    var initials: String
    /// The profile's colour as `#rrggbb`: behind the initials, or a ring around the picture.
    var color: String? = nil
    /// The profile's picture: a PNG `data:` URL drawn by the page, or a remote
    /// http(s) address. nil shows the initials.
    var image: String? = nil
}

struct SidebarPayload: Codable, Equatable, Sendable {
    var visible: Bool
    var collapsed: Bool
    var items: [SidebarItem]
    /// Order and headings of the groups. Sections with no items are skipped.
    var sections: [SidebarSection]? = nil
    /// Profile shown at the foot; nil hides it (parental lock).
    var account: SidebarAccount? = nil
    /// The Settings entry, shown as a button at the foot instead of a row.
    var settings: SidebarItem? = nil
    /// True when `visible` changed because the page did (to the source picker or back
    /// from it): the pane slides for that, as it does when the person hides it.
    var slide: Bool? = nil
}

/// State of the floating window controls (Back, sidebar toggle, search field).
struct ToolbarPayload: Codable, Equatable, Sendable {
    /// False while the player or an immersive view owns the whole window.
    var visible: Bool
    var canGoBack: Bool
    /// False on views where the web app offers no global search.
    var searchVisible: Bool
}

struct SearchPayload: Codable, Equatable, Sendable {
    /// nil leaves the field's current text alone (focus-only requests).
    var text: String?
    /// nil leaves keyboard focus where it is (text-only updates).
    var focused: Bool?
}

// Events reported to the web app.

struct EmptyPayload: Codable, Equatable, Sendable {}

struct SidebarSelectPayload: Codable, Equatable, Sendable {
    var id: String
    /// Where the pressed control is, for a page that opens out of it (the Settings gear).
    var from: OriginRect? = nil
}

/// A control's place in the window, in points from the window's left and bottom edges.
struct OriginRect: Codable, Equatable, Sendable {
    var left: Double
    var bottom: Double
    var width: Double
    var height: Double
}

struct SearchTextPayload: Codable, Equatable, Sendable {
    var text: String
}

struct SearchKeyPayload: Codable, Equatable, Sendable {
    /// "ArrowUp", "ArrowDown", "Enter" or "Escape".
    var key: String
    var shift: Bool
}

/// Whether the window is in (or on its way into) macOS full screen.
struct FullScreenPayload: Codable, Equatable, Sendable {
    var on: Bool
    /// False while the system is still animating into or out of full screen.
    var settled: Bool
}

/// Height of the title bar AppKit has slid in over the top of a full screen window, in
/// points; 0 while it is hidden and whenever the window is not full screen.
struct FullScreenBarPayload: Codable, Equatable, Sendable {
    var height: Double
}

/// How much of the window the native chrome covers, in points.
struct LayoutPayload: Codable, Equatable, Sendable {
    var titlebarInset: Double
    var sidebarWidth: Double
    var sidebarVisible: Bool
    /// Where a web control in the top-left corner can start, clear of the traffic lights.
    var controlsInset: Double
    /// How long, in milliseconds, the sidebar takes to slide to the state reported here;
    /// 0 when it changed at once. The page moves its content over the same time.
    var sidebarMotionMs: Double = 0
}

/// What the Dock icon's menu lists; labels come from the web app so they follow its language.
struct DockPayload: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable {
        var id: String
        var title: String
        /// The episode, e.g. "S2 E5"; nil for a film.
        var subtitle: String?
    }
    /// Heading above `recent`.
    var recentTitle: String
    var recent: [Entry]
    /// Label of each fixed item; nil leaves it out.
    var search: String?
    var settings: String?
}

/// A Dock menu choice: `resume` (with the title's `id`), `search` or `settings`.
struct DockActionPayload: Codable, Sendable {
    var action: String
    var id: String?
}
