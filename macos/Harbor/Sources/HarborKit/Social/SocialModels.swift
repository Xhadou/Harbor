import Foundation

// A person's page, friends and notices, as the account service answers them (service/src/social.ts,
// profile-types.ts, notifications.ts).

/// How someone can be reached.
public enum Presence: String, CaseIterable, Hashable, Sendable, Codable {
    case online, away, dnd, offline

    public init(_ value: String?, online: Bool = false) { self = value.flatMap(Presence.init) ?? (online ? .online : .offline) }

    /// As the viewer picks it.
    public var label: String {
        switch self {
        case .online: trKey("Online")
        case .away: trKey("Away")
        case .dnd: trKey("Do not disturb")
        case .offline: trKey("Appear offline")
        }
    }
    public var help: String {
        switch self {
        case .online: trKey("Active and reachable")
        case .away: trKey("Idle for now")
        case .dnd: trKey("Silence notifications")
        case .offline: trKey("Look offline to others")
        }
    }
    /// As others see it.
    public var seen: String { self == .offline ? trKey("Offline") : label }
}

public enum FriendStatus: String, Hashable, Sendable { case none, friends, outgoing, incoming }

/// What someone is watching right now, or the party they are in.
public struct NowWatching: Hashable, Sendable {
    public var party = false
    public var title: String?
    public var metaId: String?
    public var metaType: String?
    public var sub: String?
    public var poster: String?
    public var partySize: Int?
    public var paused = false
    /// Milliseconds, as all the service's times.
    public var startedAt: Int?
    /// Seconds into it, and when that was.
    public var position: Int?
    public var positionAt: Int?
    public var duration: Int?

    public init() {}

    init?(_ j: JSON?) {
        guard let o = j?.object, let kind = o.content("kind"), kind == "watching" || kind == "party" else { return nil }
        party = kind == "party"
        title = o.content("title"); metaId = o.content("metaId"); metaType = o.content("metaType"); sub = o.content("sub"); poster = o.content("posterUrl")
        partySize = o.int("partySize"); paused = o.bool("paused") ?? false; startedAt = o.int("startedAt")
        position = o.int("positionSec"); positionAt = o.int("positionAt"); duration = o.int("durationSec")
        if !party, title == nil { return nil }
    }

    /// Where it is by now: a film that isn't paused has gone on since it was told.
    public func place(now: Int) -> Int? {
        guard let duration, duration > 0 else { return nil }
        let since = paused ? 0 : positionAt.map { max(0, now - $0) / 1000 } ?? 0
        return min(max(0, (position ?? 0) + since), duration)
    }

    var sent: JSON {
        var o: JSON.Object = ["kind": .string(party ? "party" : "watching")]
        func put(_ k: String, _ v: String?, _ most: Int) { if let v = v?.nilIfBlank { o[k] = .string(String(v.prefix(most))) } }
        put("title", title, 120); put("metaId", metaId, 64); put("metaType", metaType, 16); put("sub", sub, 60)
        if let poster, poster.lowercased().hasPrefix("https://"), poster.count <= 300 { o["posterUrl"] = .string(poster) }
        if let partySize { o["partySize"] = JSON(partySize) }
        if paused { o["paused"] = true }
        if let startedAt { o["startedAt"] = JSON(startedAt) }
        if let duration, duration > 0 {
            o["durationSec"] = JSON(duration)
            o["positionSec"] = JSON(max(0, position ?? 0))
            if let positionAt { o["positionAt"] = JSON(positionAt) }
        }
        return .object(o)
    }
}

/// What a person has watched, as the page counts it (watched-breakdown.ts).
public struct WatchedCounts: Hashable, Sendable {
    public var watched = 0
    public var movies = 0
    public var episodes = 0
    public var minutes = 0
    public init(watched: Int = 0, movies: Int = 0, episodes: Int = 0, minutes: Int = 0) { self.watched = watched; self.movies = movies; self.episodes = episodes; self.minutes = minutes }
}

/// A person's page.
public struct SocialProfile: Hashable, Sendable {
    public enum FriendsShown: String, CaseIterable, Hashable, Sendable { case everyone, friends, onlyMe = "only_me" }

    public var handle: String
    public var alias: String
    public var avatar: String?
    public var slogan: String?
    public var about: String?
    /// A country's two letters.
    public var location: String?
    public var pronouns: String?
    public var online: Bool
    public var presence: Presence
    public var watching: NowWatching?
    public var memberSince: String?
    public var counts: WatchedCounts
    public var friendCount: Int
    public var isOwner: Bool
    public var friend: FriendStatus
    public var edge: String?
    public var isPrivate: Bool
    public var sharesActivity: Bool
    public var showsFriends: FriendsShown
    public var activityPublic: Bool
    public var friendsPublic: Bool
    public var stats: ProfileStats
    public var cards: ProfileCards

    public init?(_ j: JSON) {
        guard let o = j.object, let handle = o.content("handle") else { return nil }
        self.handle = handle
        alias = o.content("alias") ?? handle
        avatar = o.content("avatarUrl"); slogan = o.content("slogan"); about = o.content("description"); location = o.content("location"); pronouns = o.content("pronouns")
        online = o.bool("online") ?? false
        presence = Presence(o.content("presence"), online: online)
        watching = NowWatching(o["watching"])
        memberSince = o.content("memberSince")
        let c = o.object("counts")
        let minutes = c?.int("minutesWatched") ?? (c?.int("hoursWatched") ?? 0) * 60
        counts = WatchedCounts(watched: c?.int("watched") ?? 0, movies: c?.int("moviesWatched") ?? 0, episodes: c?.int("episodesWatched") ?? 0, minutes: minutes)
        friendCount = c?.int("friends") ?? 0
        isOwner = o.bool("isOwner") ?? false
        friend = o.content("friendStatus").flatMap(FriendStatus.init) ?? .none
        edge = o.content("friendEdgeId")
        isPrivate = o.bool("private") ?? false
        sharesActivity = o.bool("shareActivity") ?? false
        showsFriends = o.content("friendsVisibility").flatMap(FriendsShown.init) ?? .everyone
        activityPublic = o.bool("activityPublic") ?? true
        friendsPublic = o.bool("friendsPublic") ?? true
        stats = ProfileStats(o["statLayout"])
        cards = ProfileCards(o["cardLayout"])
    }
}

/// Which numbers stand at the top of a page.
public struct ProfileStats: Hashable, Sendable {
    public enum Stat: String, CaseIterable, Hashable, Sendable {
        case watchTime, episodes, movies, friends
        public var label: String {
            switch self {
            case .watchTime: trKey("Watch time")
            case .episodes: trKey("Episodes")
            case .movies: trKey("Movies")
            case .friends: trKey("Friends")
            }
        }
    }
    /// With those of other apps that this one doesn't know.
    var hidden: [String]
    init(_ j: JSON?) { hidden = (j?["hidden"].array ?? []).compactMap(\.text) }
    public var shown: [Stat] { Stat.allCases.filter { !hidden.contains($0.rawValue) } }
    public func shows(_ s: Stat) -> Bool { !hidden.contains(s.rawValue) }
    public mutating func set(_ s: Stat, _ on: Bool) { hidden.removeAll { $0 == s.rawValue }; if !on { hidden.append(s.rawValue) } }
    var stored: JSON { ["hidden": .array(hidden.map(JSON.string))] }
}

/// The parts of a page and their order (profile-card-layout.ts).
public struct ProfileCards: Hashable, Sendable {
    public enum Card: String, CaseIterable, Hashable, Sendable {
        case about, activity
        public var label: String { self == .about ? trKey("About") : trKey("Recent activity") }
    }
    var order: [String]
    var hidden: [String]
    init(_ j: JSON?) {
        order = (j?["order"].array ?? []).compactMap(\.text)
        hidden = (j?["hidden"].array ?? []).compactMap(\.text)
    }
    /// All of them as arranged; one the arrangement doesn't name comes after those it does.
    public var all: [Card] { let named = order.compactMap(Card.init); return named + Card.allCases.filter { !named.contains($0) } }
    public func shows(_ c: Card) -> Bool { !hidden.contains(c.rawValue) }
    public mutating func set(_ c: Card, _ on: Bool) { hidden.removeAll { $0 == c.rawValue }; if !on { hidden.append(c.rawValue) } }
    public mutating func move(_ c: Card, by step: Int) {
        var l = all
        guard let i = l.firstIndex(of: c), l.indices.contains(i + step) else { return }
        l.swapAt(i, i + step)
        order = l.map(\.rawValue) + order.filter { Card(rawValue: $0) == nil }
    }
    var stored: JSON { ["order": .array(order.map(JSON.string)), "hidden": .array(hidden.map(JSON.string))] }
}

public struct Friend: Hashable, Sendable, Identifiable {
    public var handle: String
    public var alias: String
    public var avatar: String?
    public var slogan: String?
    public var presence: Presence
    /// The viewer's friend as well.
    public var mutual: Bool
    public var id: String { handle }

    init?(_ j: JSON) {
        guard let o = j.object, let handle = o.content("handle") else { return nil }
        self.handle = handle
        alias = o.content("alias") ?? handle; avatar = o.content("avatarUrl"); slogan = o.content("slogan"); mutual = o.bool("mutual") ?? false
        presence = Presence(o.content("presence") ?? o.content("status"), online: o.bool("online") ?? false)
    }
}

public struct FriendRequest: Hashable, Sendable, Identifiable {
    public let id: String
    public var from: Friend
    public var slogan: String?

    init?(_ j: JSON) {
        guard let id = j["edgeId"]?.text, let from = j["from"].flatMap(Friend.init) else { return nil }
        self.id = id; self.from = from; slogan = j["slogan"]?.content
    }
}

public struct SocialActivity: Hashable, Sendable, Identifiable {
    public let id: String
    public var finished: Bool
    public var title: String
    public var poster: String?
    public var subtitle: String?
    public var metaId: String?
    /// Milliseconds.
    public var at: Int?

    init?(_ j: JSON) {
        guard let o = j.object, let id = o["id"]?.text, let title = o.content("title") else { return nil }
        self.id = id; self.title = title
        finished = o.content("kind") == "finished"
        poster = o.content("posterUrl"); subtitle = o.content("subtitle"); metaId = o.content("metaId")
        at = o.int("at") ?? o.content("at").flatMap(ISODate.instantMs)
    }
}

/// Something the viewer is told.
public struct SocialNote: Hashable, Sendable, Identifiable {
    public let id: String
    public var kind: String
    public var title: String?
    public var body: String?
    /// What it is about: a collection a friend sent.
    public var target: String?
    public var at: Int
    public var read: Bool

    init?(_ j: JSON) {
        guard let o = j.object, let id = o["id"]?.text else { return nil }
        self.id = "s:\(id)"
        kind = o.content("type") ?? "system"
        // The service's sentence about a collection names who sent it and which one.
        let share = kind == "collection-share"
        title = share ? nil : o.content("title")
        body = share ? o.content("title") : o.content("body")
        target = o["entityId"]?.text
        at = o.int("createdAt") ?? o.content("createdAt").flatMap(ISODate.instantMs) ?? 0
        read = o.bool("read") ?? false
    }

    /// In the viewer's words where the kind is known.
    public var words: String {
        switch kind {
        case "friend-request": trKey("Friend request")
        case "collection-share": trKey("A friend sent you a collection")
        case "system": trKey("Message from Harbor")
        default: title ?? trKey("Notification")
        }
    }
}

public struct SocialNews: Hashable, Sendable {
    public var notes: [SocialNote]
    public var requests: [FriendRequest]

    init(_ j: JSON) {
        // Requests are shown on their own, from the list of those still open.
        notes = (j["notifications"].array ?? []).compactMap(SocialNote.init).filter { $0.kind != "friend-request" }.sorted { $0.at > $1.at }
        requests = (j["pending"].array ?? []).compactMap(FriendRequest.init)
    }
}

/// A copy of a friend's collection, held for the viewer for thirty days.
public struct SentCollection: Hashable, Sendable {
    public let id: String
    public var handle: String
    public var collection: TitleCollection

    init?(_ j: JSON) {
        guard let id = j["id"].text, let handle = j["from"]?["handle"].content, let c = j["collection"].flatMap(TitleCollection.init(json:)), !c.name.isBlank else { return nil }
        self.id = id; self.handle = handle; collection = c
    }
}
