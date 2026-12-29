import Foundation

// What people say about a title on Trakt and AniList (trakt/comments.ts, anilist/threads.ts).

/// One comment, whichever of the two it is from.
public struct TitleComment: Identifiable, Hashable, Sendable {
    public var id: Int
    public var name: String
    public var picture: String?
    public var text: CommentText
    public var spoiler = false
    public var likes = 0
    public var liked = false
    public var replies = 0
    public var at = 0
    /// Half stars, one to ten.
    public var stars: Int?
    public var mine = false
}

public struct CommentThread: Identifiable, Hashable, Sendable {
    public var id: Int
    public var title: String
    public var text: CommentText?
    public var name: String
    public var picture: String?
    public var at = 0
    public var replies = 0
    public var views = 0
    public var locked = false
    public var pinned = false
    public var link: String?
}

public enum CommentOrder: String, CaseIterable, Sendable { case likes, newest, oldest }

/// Why something that was written didn't get there, in the service's own words where it gave any.
public struct CommentFailure: Error, Hashable, Sendable {
    public var said: String?
}

/// Trakt's comments on a film, a show or one episode of it. Reading takes no sign-in.
public struct TraktComments: Sendable {
    public static let page = 20
    let trackers: Trackers
    let profile: String
    let ids: TrackedIds
    let episode: SeasonEpisode?

    /// Nil for an anime, which Trakt files differently, and for what it can't be asked about.
    init?(_ trackers: Trackers, profile: String, ids: TrackedIds, episode: SeasonEpisode?) {
        guard !ids.isAnime, ids.trakt != nil else { return nil }
        self.trackers = trackers; self.profile = profile; self.ids = ids; self.episode = episode
    }

    private var place: String {
        let id = ids.imdb ?? "tmdb:\(ids.tmdb ?? 0)"
        guard let e = episode else { return ids.isMovie ? "/movies/\(id)" : "/shows/\(id)" }
        return "/shows/\(id)/seasons/\(e.season)/episodes/\(e.episode)"
    }

    /// Its page on trakt.tv.
    public var link: String {
        let id = ids.tmdb.map { "tmdb:\($0)" } ?? ids.imdb ?? ""
        let there = episode.map { "shows/\(id)/seasons/\($0.season)/episodes/\($0.episode)" } ?? "\(ids.isMovie ? "movies" : "shows")/\(id)"
        return "https://app.trakt.tv/\(there)?mode=media"
    }

    public var me: String? { get async { await trackers.session(profile, .trakt).map { $0.username ?? "" } } }

    public func list(_ order: CommentOrder, page: Int) async throws -> [TitleComment] {
        try await list(order.rawValue, page: page, size: Self.page)
    }

    func list(_ sort: String, page: Int, size: Int) async throws -> [TitleComment] {
        try await read("\(place)/comments/\(sort)?extended=images&page=\(page)&limit=\(size)")
    }

    public func replies(to id: Int) async throws -> [TitleComment] { try await read("/comments/\(id)/replies?extended=images") }

    private func read(_ path: String) async throws -> [TitleComment] {
        let r = try await trackers.traktReading(profile, path)
        guard r.ok, let list = r.json?.array else { throw BrowseFailure.refused(r.status) }
        let me = await me
        return list.compactMap { Self.comment($0, me: me) }
    }

    static func comment(_ j: JSON, me: String?) -> TitleComment? {
        guard let id = j["id"].looseInt, let said = j["comment"].content, let u = j["user"].object, let name = u.content("username") else { return nil }
        let slug = u.object("ids")?.content("slug")
        let picture = u.object("images")?.object("avatar")?.content("full") ?? slug.map { "https://walter.trakt.tv/users/\($0)/avatars/medium" }
        return TitleComment(id: id, name: u.content("name")?.trimmed.nilIfBlank ?? name, picture: picture, text: CommentText(plain: said), spoiler: j["spoiler"]?.bool ?? false,
                            likes: j["likes"].looseInt ?? 0, replies: j["replies"].looseInt ?? 0, at: j["created_at"].content.flatMap(ISODate.instantMs) ?? 0,
                            stars: j["user_stats"]?["rating"]?.looseInt.flatMap { $0 > 0 ? $0 : nil }, mine: me.map { !$0.isEmpty && $0 == name } ?? false)
    }

    // MARK: Writing

    /// An episode goes by a number of its own, which Trakt is asked for: with the show's, the words would land on something else.
    private func subject() async throws -> (kind: String, ids: JSON.Object) {
        guard episode != nil else { return (ids.isMovie ? "movie" : "show", ids.trakt ?? JSON.Object()) }
        let r = try await trackers.traktReading(profile, place)
        guard r.ok, let own = r.json?["ids"]?.object?.int("trakt") else { throw CommentFailure() }
        return ("episode", ["trakt": JSON(own)])
    }

    public func write(_ words: String, spoiler: Bool) async throws -> TitleComment {
        let s = try await subject()
        let r = try await trackers.reply(profile, .trakt, "POST", "/comments?extended=images", json: ["comment": .string(words), "spoiler": .bool(spoiler), "review": false, "share": false, s.kind: ["ids": .object(s.ids)]])
        guard r.ok, let j = r.json, var c = Self.comment(j, me: await me) else { throw CommentFailure(said: Self.reason(r)) }
        c.mine = true
        return c
    }

    /// "comment - must be at least 5 words" without the name of the field.
    static func reason(_ r: HTTPResponse) -> String? {
        guard let o = r.json?.object else { return nil }
        let first = o.object("errors")?.first { $0.value.array?.isEmpty == false }?.value.array?.first?.content
        return (first ?? o.content("error_description") ?? o.content("error"))?.replacing(/^\w+\s*-\s*/, with: "").trimmed.nilIfBlank
    }

    public func like(_ id: Int, _ on: Bool) async throws { try await did(on ? "POST" : "DELETE", "/comments/\(id)/like") }
    public func remove(_ id: Int) async throws { try await did("DELETE", "/comments/\(id)") }

    private func did(_ method: String, _ path: String, json: JSON? = nil) async throws {
        let r = try await trackers.reply(profile, .trakt, method, path, json: json)
        guard r.ok else { throw BrowseFailure.refused(r.status) }
    }

    // MARK: The viewer's own rating

    private var bucket: String { episode != nil ? "episodes" : ids.isMovie ? "movies" : "shows" }

    /// One to ten, or nil without one. Trakt has only the whole list to give.
    public func rating() async throws -> Int? {
        guard let list = try await trackers.ask(profile, .trakt, "GET", "/sync/ratings/\(bucket)")?.array else { throw BrowseFailure.unreachable }
        return list.first { r in
            guard let theirs = r[episode != nil || !ids.isMovie ? "show" : "movie"]?["ids"]?.object,
                  (ids.imdb != nil && theirs.content("imdb") == ids.imdb) || (ids.tmdb != nil && theirs.int("tmdb") == ids.tmdb) else { return false }
            guard let e = episode else { return true }
            return r["episode"]?["season"]?.looseInt == e.season && r["episode"]?["number"]?.looseInt == e.episode
        }?["rating"]?.looseInt
    }

    public func rate(_ stars: Int?) async throws {
        let s = try await subject()
        var item: JSON.Object = ["ids": .object(s.ids)]
        if let stars { item["rating"] = JSON(stars) }
        try await did("POST", stars == nil ? "/sync/ratings/remove" : "/sync/ratings", json: [bucket: [.object(item)]])
    }
}

/// AniList's threads about an anime. They are read with the viewer's own sign-in, as in the released app.
public struct AniListThreads: Sendable {
    public static let page = 20
    let trackers: Trackers
    let profile: String
    let media: Int

    init?(_ trackers: Trackers, profile: String, ids: TrackedIds) {
        guard let n = ids.aniList else { return nil }
        self.trackers = trackers; self.profile = profile; media = n
    }

    public var isConnected: Bool { get async { await trackers.session(profile, .aniList) != nil } }

    private static let user = "user { id name avatar { medium large } }"
    private static let thread = "id title bodyHtml: body(asHtml: true) replyCount viewCount isLocked isSticky createdAt siteUrl \(user)"
    private static let comment = "id commentHtml: comment(asHtml: true) likeCount isLiked createdAt \(user)"

    private func ask(_ query: String, _ v: JSON.Object) async throws -> JSON {
        let r = try await trackers.reply(profile, .aniList, "POST", "", json: ["query": .string(query), "variables": .object(v)])
        guard r.ok, let data = r.json?["data"], data.object != nil, r.json?["errors"]?.array?.isEmpty != false else { throw CommentFailure(said: Self.reason(r)) }
        return data
    }

    static func reason(_ r: HTTPResponse) -> String? {
        (r.json?["errors"]?.array ?? []).compactMap { e in
            if let v = e["validation"]?.object { return v.map { $0.value.array?.compactMap(\.content).joined(separator: ", ") ?? $0.value.content ?? "" }.joined(separator: "; ") }
            return e["message"]?.content
        }.filter { !$0.isEmpty }.joined(separator: "; ").nilIfBlank
    }

    public func list(page: Int) async throws -> (threads: [CommentThread], more: Bool) {
        let p = try await ask("query ($media: Int, $page: Int, $size: Int) { Page(page: $page, perPage: $size) { threads(mediaCategoryId: $media, sort: [ID_DESC]) { \(Self.thread) } pageInfo { hasNextPage } } }",
                              ["media": JSON(media), "page": JSON(page), "size": JSON(Self.page)])["Page"]
        return ((p?["threads"]?.array ?? []).compactMap(Self.thread), p?["pageInfo"]?["hasNextPage"]?.bool ?? false)
    }

    public func comments(in thread: Int) async throws -> [TitleComment] {
        let me = await me
        return try await ask("query ($thread: Int) { Page { threadComments(threadId: $thread, sort: [ID]) { \(Self.comment) } } }", ["thread": JSON(thread)])["Page"]?["threadComments"]?.array?.compactMap { Self.comment($0, me: me) } ?? []
    }

    private var me: Int? { get async { await trackers.session(profile, .aniList)?.userId } }

    public func write(_ words: String, in thread: Int) async throws -> TitleComment {
        let d = try await ask("mutation ($thread: Int, $words: String) { SaveThreadComment(threadId: $thread, comment: $words) { \(Self.comment) } }", ["thread": JSON(thread), "words": .string(words)])
        guard let j = d["SaveThreadComment"], var c = Self.comment(j, me: await me) else { throw CommentFailure() }
        c.mine = true
        return c
    }

    public func start(_ title: String, _ words: String) async throws -> CommentThread {
        let d = try await ask("mutation ($title: String, $body: String, $categories: [Int], $media: [Int]) { SaveThread(title: $title, body: $body, categories: $categories, mediaCategories: $media) { \(Self.thread) } }",
                              ["title": .string(title), "body": words.isEmpty ? .null : .string(words), "categories": [1], "media": [JSON(media)]])
        guard let t = d["SaveThread"].flatMap(Self.thread) else { throw CommentFailure() }
        return t
    }

    /// How it stands after: liked or not, and by how many.
    public func like(_ id: Int) async throws -> (liked: Bool, likes: Int)? {
        let l = try await ask("mutation ($id: Int) { ToggleLikeV2(id: $id, type: THREAD_COMMENT) { ... on ThreadComment { id likeCount isLiked } } }", ["id": JSON(id)])["ToggleLikeV2"]
        guard let liked = l?["isLiked"]?.bool, let n = l?["likeCount"]?.looseInt else { return nil }
        return (liked, n)
    }

    public func remove(_ id: Int) async throws {
        guard try await ask("mutation ($id: Int) { DeleteThreadComment(id: $id) { deleted } }", ["id": JSON(id)])["DeleteThreadComment"]?["deleted"]?.bool == true else { throw CommentFailure() }
    }

    static func thread(_ j: JSON) -> CommentThread? {
        guard let id = j["id"].looseInt, let title = j["title"].content else { return nil }
        let u = j["user"]?.object
        return CommentThread(id: id, title: title, text: j["bodyHtml"].content?.nilIfBlank.map { CommentText(html: $0) }, name: u?.content("name") ?? "?", picture: picture(u), at: (j["createdAt"].looseInt ?? 0) * 1000,
                             replies: j["replyCount"].looseInt ?? 0, views: j["viewCount"].looseInt ?? 0, locked: j["isLocked"]?.bool ?? false, pinned: j["isSticky"]?.bool ?? false, link: j["siteUrl"].content)
    }

    static func comment(_ j: JSON, me: Int?) -> TitleComment? {
        guard let id = j["id"].looseInt, let html = j["commentHtml"].content else { return nil }
        let u = j["user"]?.object
        return TitleComment(id: id, name: u?.content("name") ?? "?", picture: picture(u), text: CommentText(html: html), likes: j["likeCount"].looseInt ?? 0, liked: j["isLiked"]?.bool ?? false,
                            at: (j["createdAt"].looseInt ?? 0) * 1000, mine: me != nil && u?.int("id") == me)
    }

    private static func picture(_ u: JSON.Object?) -> String? { u?.object("avatar")?.content("medium") ?? u?.object("avatar")?.content("large") }
}

extension TrackerLists {
    public func traktComments(_ ids: TrackedIds, episode: SeasonEpisode? = nil) -> TraktComments? { TraktComments(trackers, profile: profile, ids: ids, episode: episode) }
    public func aniListThreads(_ ids: TrackedIds) -> AniListThreads? { AniListThreads(trackers, profile: profile, ids: ids) }
}
