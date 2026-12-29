import Foundation

/// A title the Dock icon's menu lists.
public struct DockTitle: Codable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var subtitle: String?
    public init(id: String, title: String, subtitle: String? = nil) { self.id = id; self.title = title; self.subtitle = subtitle }

    public var label: String { subtitle.map { "\(title) · \($0)" } ?? title }
}

/// The Dock icon's menu while Harbor is quit (dock-menu.ts): the last profile's titles unless it has
/// a PIN or is a child's, then only Search and Settings. The Dock's plug-in reads it
/// (macos/HarborDockTile).
public struct QuitMenu: Codable, Hashable, Sendable {
    public var profileId: String
    public var recentTitle: String
    public var recent: [DockTitle]
    public var search: String
    public var settings: String

    public static let limit = 5
    public static let menuFile = "dock-menu.json", choiceFile = "dock-choice.json"

    public init(profileId: String, hasPin: Bool, kid: Bool, recent: [DockTitle], recentTitle: String, search: String, settings: String) {
        self.profileId = profileId
        self.recentTitle = recentTitle
        self.recent = hasPin || kid ? [] : Array(recent.prefix(Self.limit))
        self.search = search
        self.settings = settings
    }

    public func save(in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Put in place whole: the plug-in may read at any moment.
        try JSONEncoder().encode(self).write(to: folder.appendingPathComponent(Self.menuFile), options: .atomic)
    }
}

/// What was picked in the Dock's menu; while Harbor was quit, as the plug-in wrote it.
public struct DockChoice: Codable, Hashable, Sendable {
    public enum Action: String, Codable, Sendable { case resume, search, settings }
    public var action: Action
    public var id: String?
    public var profileId: String?
    /// Milliseconds since 1970.
    public var at: Int = 0

    public init(_ action: Action, id: String? = nil, profileId: String? = nil, at: Int = 0) {
        self.action = action; self.id = id; self.profileId = profileId; self.at = at
    }

    /// An older choice is from a launch that never came up; acting on it later would surprise.
    public static let life = 60_000

    /// The pending choice, removed so it is acted on once.
    public static func take(in folder: URL, now: Int = nowMs()) -> DockChoice? {
        let file = folder.appendingPathComponent(QuitMenu.choiceFile)
        guard let data = try? Data(contentsOf: file) else { return nil }
        try? FileManager.default.removeItem(at: file)
        guard let c = try? JSONDecoder().decode(DockChoice.self, from: data), max(0, now - c.at) <= life else { return nil }
        return c
    }

    /// Whom a launch by this choice goes straight in as. A title opens its own profile while that
    /// still has no PIN; Search and Settings wait for the viewer to pick (`nil`). `false`: dropped.
    public func plan(profiles: [Profile], hasPin: (Profile) -> Bool) -> (acts: Bool, profile: Profile?) {
        guard action == .resume else { return (true, nil) }
        guard id != nil, let p = profiles.first(where: { $0.syncId == profileId }), !p.kid, !hasPin(p) else { return (false, nil) }
        return (true, p)
    }
}
