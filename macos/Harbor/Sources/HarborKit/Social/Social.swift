import Foundation

public enum SocialFailure: Error, Hashable, Sendable {
    case offline, missing, notFriends, blocked, signedOut
    /// Milliseconds the service wants to be left alone for.
    case tooMany(Int)
    case refused(Int)
}

/// The account service's pages, friends and notices, with the account's own sign-in.
public struct Social: Sendable {
    private let account: HarborAccount
    public init(_ account: HarborAccount) { self.account = account }

    public enum Reason: String, CaseIterable, Hashable, Sendable {
        case name = "offensive-name", content = "offensive-content", impersonation, harassment, spam, other
        public var label: String {
            switch self {
            case .name: trKey("Offensive name or picture")
            case .content: trKey("Offensive text")
            case .impersonation: trKey("Pretending to be someone else")
            case .harassment: trKey("Harassment")
            case .spam: trKey("Spam")
            case .other: trKey("Something else")
            }
        }
    }

    @discardableResult
    private func call(_ method: String, _ path: String, _ body: JSON? = nil) async throws -> JSON {
        try Self.read(await account.social(method, path, body: body.map { $0.data }))
    }

    static func read(_ r: HTTPResponse) throws -> JSON {
        let j = r.json ?? .null
        if r.ok { return j }
        let word = j["error"].text
        switch r.status {
        case 401: throw SocialFailure.signedOut
        case 429: throw SocialFailure.tooMany(min(max(r.retryAfter ?? 60, 1), 600) * 1000)
        case _ where word == "not_friends": throw SocialFailure.notFriends
        case _ where word == "blocked_text": throw SocialFailure.blocked
        case 404: throw SocialFailure.missing
        default: throw SocialFailure.refused(r.status)
        }
    }

    private static func part(_ s: String) -> String { s.trimmed.lowercased().queryEncoded }
    private static func list<T>(_ j: JSON, _ key: String, _ make: (JSON) -> T?) -> [T] { (j.array ?? j[key].array ?? []).compactMap(make) }

    // MARK: Pages

    public func profile(_ handle: String) async throws -> SocialProfile {
        guard let p = SocialProfile(try await call("GET", "/u/\(Self.part(handle))")) else { throw SocialFailure.missing }
        return p
    }
    public func friends(of handle: String) async throws -> [Friend] { Self.list(try await call("GET", "/u/\(Self.part(handle))/friends"), "friends", Friend.init) }
    public func activity(of handle: String) async throws -> [SocialActivity] {
        let j = try await call("GET", "/u/\(Self.part(handle))/activity?limit=24")
        return Self.list(j, "activity", SocialActivity.init) + (j["items"].array ?? []).compactMap(SocialActivity.init)
    }

    /// What the page's owner changed of it; the page as it is then.
    public struct Edit: Sendable {
        var o = JSON.Object()
        public init() {}
        public var isEmpty: Bool { o.isEmpty }
        public mutating func alias(_ s: String) { o["alias"] = .string(s.trimmed) }
        public mutating func slogan(_ s: String) { o["slogan"] = .string(s.trimmed) }
        public mutating func about(_ s: String) { o["description"] = .string(s.trimmed) }
        public mutating func location(_ s: String) { o["location"] = .string(s) }
        public mutating func pronouns(_ s: String) { o["pronouns"] = .string(s.trimmed) }
        public mutating func isPrivate(_ on: Bool) { o["private"] = .bool(on) }
        public mutating func sharesActivity(_ on: Bool) { o["shareActivity"] = .bool(on) }
        public mutating func showsFriends(_ f: SocialProfile.FriendsShown) { o["friendsVisibility"] = .string(f.rawValue) }
        public mutating func stats(_ s: ProfileStats) { o["statLayout"] = s.stored }
        public mutating func cards(_ c: ProfileCards) { o["cardLayout"] = c.stored }
        public mutating func presence(_ p: Presence) { o["presence"] = .string(p.rawValue) }
        public mutating func watching(_ w: NowWatching?) { o["watching"] = w?.sent ?? .null }
    }

    @discardableResult
    public func edit(_ e: Edit) async throws -> SocialProfile? { SocialProfile(try await call("PATCH", "/me/profile", .object(e.o))) }

    /// The picture's new address.
    public func setPicture(_ data: Data, type: String) async throws -> String? {
        let mark = "harbor-\(UUID().uuidString)"
        var body = Data("--\(mark)\r\nContent-Disposition: form-data; name=\"avatar\"; filename=\"avatar\"\r\nContent-Type: \(type)\r\n\r\n".utf8)
        body.append(data)
        body.append(Data("\r\n--\(mark)--\r\n".utf8))
        return try Self.read(await account.social("POST", "/profile/avatar", body: body, type: "multipart/form-data; boundary=\(mark)"))["avatarUrl"].content
    }
    public func removePicture() async throws { try await call("POST", "/profile/avatar/remove", [:]) }

    public func report(_ handle: String, _ reason: Reason, _ details: String) async throws {
        try await call("POST", "/report", ["handle": .string(handle.trimmed.lowercased()), "reason": .string(reason.rawValue), "details": .string(String(details.trimmed.prefix(500)))])
    }

    // MARK: Friends

    public func friends() async throws -> [Friend] { Self.list(try await call("GET", "/friends"), "friends", Friend.init) }
    public func ask(_ handle: String) async throws { try await call("POST", "/friends/request", ["handle": .string(handle.trimmed.lowercased())]) }
    public func accept(_ edge: String) async throws { try await call("POST", "/friends/\(edge.queryEncoded)/accept") }
    public func decline(_ edge: String) async throws { try await call("POST", "/friends/\(edge.queryEncoded)/decline") }
    /// Ends a friendship, or takes back a request.
    public func remove(_ handle: String) async throws { try await call("POST", "/friends/remove", ["handle": .string(handle.trimmed.lowercased())]) }

    /// People by name; the service looks from two letters on.
    public func search(_ text: String) async throws -> [Friend] {
        var q = text.trimmed
        if q.hasPrefix("@") { q.removeFirst() }
        guard q.count >= 2 else { return [] }
        return Self.list(try await call("GET", "/users/search?q=\(q.queryEncoded)"), "users", Friend.init)
    }

    // MARK: Collections

    /// Sends a friend a copy; what is changed later doesn't reach them.
    public func send(_ c: TitleCollection, to handle: String) async throws {
        var o: JSON.Object = ["id": .string(c.id), "name": .string(c.name), "numbered": .bool(c.numbered), "items": .array(c.items.prefix(MyCollections.mostItems).map { i in
            var o: JSON.Object = ["id": .string(i.id), "type": .string(i.type), "name": .string(i.name)]
            if let a = i.altTitle { o["altTitle"] = .string(a) }
            if let p = i.poster { o["poster"] = .string(p) }
            return .object(o)
        })]
        if let d = c.description { o["description"] = .string(d) }
        try await call("POST", "/collections/send", ["handle": .string(handle.trimmed.lowercased()), "collection": .object(o)])
    }
    public func sent(_ id: String) async throws -> SentCollection {
        guard let s = SentCollection(try await call("GET", "/collections/share/\(id.queryEncoded)")) else { throw SocialFailure.missing }
        return s
    }
    public func discard(_ id: String) async throws { try await call("POST", "/collections/share/\(id.queryEncoded)/discard", [:]) }

    // MARK: Told and asked by the app itself

    /// `active` says the viewer is here; a hidden window asks without it.
    public func news(active: Bool) async throws -> SocialNews { SocialNews(try await call("GET", active ? "/me/poll?active=1" : "/me/poll")) }
    public func markRead() async throws { try await call("POST", "/me/notifications/read", [:]) }
    public func tell(_ list: [ActivityTold]) async throws { try await call("POST", "/activity", ["items": .array(list.map(\.sent))]) }
    public func tell(_ c: WatchedCounts) async throws {
        try await call("POST", "/u/me/stats", ["watched": JSON(c.watched), "moviesWatched": JSON(c.movies), "episodesWatched": JSON(c.episodes), "minutesWatched": JSON(c.minutes), "authoritative": true])
    }
}
