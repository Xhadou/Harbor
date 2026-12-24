import Foundation

/// What the account tells its owner: friend requests, collections friends sent, messages from
/// Harbor (lib/social/notifications.ts, friends.ts, collection-share.ts).
public struct AccountNotice: Hashable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case friendRequest = "friend-request", friendAccepted = "friend-accepted", collection = "collection-share", badge = "badge-received", system, other }
    public var id: String
    public var kind: Kind
    /// The service's own sentence.
    public var text: String
    public var target: String?
    public var at: Date?
    public var read: Bool
    /// A badge the account got: its name, and the name or the address of its picture.
    public var badge: String?
    var icon: String?

    init?(_ j: JSON) {
        guard let o = j.object, let id = o.string("id") else { return nil }
        self.id = "s:\(id)"
        let type = o.string("type")
        kind = type == "badge-earned" ? .badge : type.flatMap(Kind.init) ?? .other
        if kind == .badge { badge = o.object("data")?.content("name"); icon = o.object("data")?.content("icon") ?? badge }
        text = [o.content("title"), o.content("body")].compactMap { $0 }.joined(separator: "\n")
        target = o.content("entityId")
        at = Self.date(o["createdAt"])
        read = o.bool("read") ?? false
    }

    private static let badges: Set<String> = ["addon_developer_v2", "admin", "beta", "community_manager", "content_creator", "contri", "dev", "donator", "moderator", "og", "stremio_supporter", "tester",
                                              "theme_creator", "top_donator", "top_theme_creator", "translator", "verified", "vip"]

    /// The badge's picture (badge-catalog.ts).
    public func picture(api: String) -> String? {
        guard let i = icon?.trimmed else { return nil }
        if Self.badges.contains(i.lowercased()) { return "\(api)/themes/api/images/badges/\(i.lowercased()).webp" }
        return i.lowercased().hasPrefix("https://") || i.lowercased().hasPrefix("http://") ? i : nil
    }

    static func date(_ j: JSON?) -> Date? {
        if let ms = j?.double { return Date(timeIntervalSince1970: ms / 1000) }
        return j?.string.flatMap { (try? Date($0, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true))) ?? (try? Date($0, strategy: .iso8601)) }
    }
}

public struct FriendRequest: Hashable, Sendable, Identifiable {
    public var id: String
    public var handle: String
    public var alias: String
    public var picture: String?
    public var slogan: String?

    init?(_ j: JSON) {
        guard let o = j.object, let id = o.string("edgeId"), let from = o.object("from"), let handle = from.string("handle") else { return nil }
        self.id = id; self.handle = handle
        alias = from.content("alias") ?? "@\(handle)"; picture = from.content("avatarUrl"); slogan = o.content("slogan")
    }
}

public struct AccountInbox: Hashable, Sendable {
    public var notices: [AccountNotice] = []
    public var requests: [FriendRequest] = []
    public init() {}

    init(_ o: JSON.Object) {
        // Requests have a list of their own.
        notices = (o.array("notifications") ?? []).compactMap(AccountNotice.init).filter { $0.kind != .friendRequest }.stableSorted { ($0.at ?? .distantPast) > ($1.at ?? .distantPast) }
        requests = (o.array("pending") ?? []).compactMap(FriendRequest.init)
    }

    /// Without what this Mac was told to forget.
    public func shown(_ gone: Set<String>) -> [AccountNotice] { notices.filter { !gone.contains($0.id) } }
    public func count(_ gone: Set<String>) -> Int { shown(gone).filter { !$0.read }.count + requests.count }
}

/// A copy of a friend's collection, held by the service until it is answered.
public struct SharedCollection: Hashable, Sendable {
    public enum Outcome: Sendable { case saved, already, failed }
    public var id: String
    public var from: String
    public var collection: TitleCollection
    private let raw: JSON.Object

    init?(_ j: JSON) {
        guard let o = j.object, let id = o.string("id"), let from = o.object("from")?.string("handle"), let raw = o.object("collection"), let c = TitleCollection(json: .object(raw)) else { return nil }
        self.id = id; self.from = from; collection = c; self.raw = raw
    }
}

extension HarborAccount {
    /// `inUse` tells friends this account is online.
    public func inbox(inUse: Bool) async throws -> AccountInbox {
        let text = try await authed("\(api)/social/me/poll\(inUse ? "?active=1" : "")")
        guard let o = (try? JSON(parsing: text))?.object else { throw unexpectedAnswer() }
        return AccountInbox(o)
    }

    public func readNotices() async throws { _ = try await authed("\(api)/social/me/notifications/read", .object([:])) }
    public func answer(_ request: FriendRequest, accept: Bool) async throws { _ = try await authed("\(api)/social/friends/\(Self.part(request.id))/\(accept ? "accept" : "decline")", .object([:])) }

    public func share(_ id: String) async throws -> SharedCollection {
        let text = try await authed("\(api)/social/collections/share/\(Self.part(id))")
        guard let s = (try? JSON(parsing: text)).flatMap(SharedCollection.init) else { throw unexpectedAnswer() }
        return s
    }

    public func discardShare(_ id: String) async throws { _ = try await authed("\(api)/social/collections/share/\(Self.part(id))/discard", .object([:])) }

    private nonisolated static func part(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_"))) ?? s }
}

extension MyCollections {
    /// Puts a copy of what a friend sent among one's own. The same one twice finds the first.
    public func keep(_ s: SharedCollection) -> SharedCollection.Outcome {
        if has(from: s.from, id: s.collection.id) { return .already }
        do {
            let id = try create(s.collection.name, items: s.collection.items, description: s.collection.description ?? "")
            try note(id, from: s.from, source: s.collection.id, numbered: s.collection.numbered)
            return .saved
        } catch { return .failed }
    }
}

/// A word from Harbor to everybody (lib/announcements.ts), shown once.
public struct Announcement: Hashable, Sendable, Identifiable {
    public struct Section: Hashable, Sendable { public var heading: String?; public var items: [String] }
    public static let seenKey = "harbor.announce.seen"
    public var id: String
    public var title: String
    /// Over any page; else for the Anime page.
    public var everywhere: Bool
    public var label: String?
    public var logo: String?
    public var hero: String?
    public var button: String?
    public var intro: String?
    public var sections: [Section]

    public init?(_ j: JSON?) {
        guard let o = j?.object, let id = o.content("id"), let title = o.content("title"), o.bool("active") == true else { return nil }
        self.id = id; self.title = title
        everywhere = o.bool("global") ?? false
        label = o.content("label"); logo = o.content("logo"); hero = o.content("hero"); button = o.content("cta"); intro = o.content("intro")
        sections = (o.array("body") ?? []).compactMap { s in s.object.map { Section(heading: $0.content("heading"), items: $0.array("items")?.compactMap(\.string) ?? []) } }
    }

    /// Nothing where nothing is announced, and where the service doesn't answer.
    public static func fetch(_ http: HTTPClient, api: String) async -> Announcement? {
        guard let r = try? await http.send(HTTPRequest("GET", "\(api)/announcements.json")), r.ok else { return nil }
        return Announcement(r.json)
    }
}

/// Setup on a new Mac: a language, Stremio, something to play from (setup-steps.ts).
public enum SetupStep: String, CaseIterable, Sendable {
    case language, stremio, source, done
    public enum Forward: Sendable { case go, skip, finish }

    /// One button that reads "Skip" until the step has what it asks for.
    public func forward(signedIn: Bool, sources: Int) -> Forward {
        switch self {
        case .language: .go
        case .stremio: signedIn ? .go : .skip
        case .source: sources > 0 ? .go : .skip
        case .done: .finish
        }
    }
}

/// First-run setup and the tips, each once on a Mac (`harbor.onboarding`).
public struct Tips: Sendable {
    public enum Tip: String, Sendable { case tmdb = "tmdb-nudge", playMode = "play-mode-hint" }
    public static let key = "harbor.onboarding"
    private let store: any Store
    public init(_ store: any Store) { self.store = store }

    private var doc: JSON.Object { store.string(Self.key).flatMap { try? JSON(parsing: $0) }?.object ?? [:] }
    private func write(_ o: JSON.Object) { store.set(JSON.object(o).serialized, for: Self.key) }

    public var setUp: Bool { doc.bool("onboarded") ?? false }
    public func finishSetup() { var o = doc; o["onboarded"] = true; write(o) }
    public func resetTips() { var o = doc; o["nudges"] = nil; write(o) }
    public func told(_ t: Tip) -> Bool { doc.object("nudges")?.bool(t.rawValue) ?? false }
    public func tell(_ t: Tip) {
        var o = doc, n = o.object("nudges") ?? [:]
        n[t.rawValue] = true
        o["nudges"] = .object(n)
        write(o)
    }
}
