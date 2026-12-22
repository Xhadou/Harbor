import Foundation

/// What plays after this, picked by hand: titles and episodes in the order they were added, each
/// profile's own and kept on this Mac (queue.ts).
public struct WatchQueue: Sendable {
    public struct Item: Hashable, Sendable, Identifiable {
        public var id: String
        public var type: String
        public var titleId: String
        public var name: String
        public var poster: String?
        public var background: String?
        public var genres: [String]
        /// The episode, for a show.
        public var video: Video?

        public init(type: String, titleId: String, name: String, poster: String?, background: String?, genres: [String] = [], video: Video?) {
            self.type = type; self.titleId = titleId; self.name = name; self.poster = poster; self.background = background
            self.genres = genres; self.video = video
            id = video?.id ?? titleId
        }

        var json: JSON {
            var o = JSON.Object([("type", .string(type)), ("id", .string(titleId)), ("name", .string(name)),
                                 ("poster", JSON(poster)), ("background", JSON(background)), ("genres", .array(genres.map(JSON.string)))])
            if let v = video {
                o["video"] = ["id": .string(v.id), "title": JSON(v.title ?? v.name), "season": JSON(v.season), "episode": JSON(v.episode), "thumbnail": JSON(v.thumbnail)]
            }
            return .object(o)
        }

        init?(_ j: JSON) {
            guard let o = j.object, let titleId = o.string("id"), let type = o.string("type") else { return nil }
            let video = o.object("video").flatMap { v in
                v.string("id").map { Video(id: $0, title: v.string("title"), season: v.int("season") ?? 0, episode: v.int("episode") ?? 0, thumbnail: v.string("thumbnail")) }
            }
            self.init(type: type, titleId: titleId, name: o.string("name") ?? "", poster: o.string("poster"), background: o.string("background"),
                      genres: o.strings("genres") ?? [], video: video)
        }
    }

    private let store: Store
    private let key: String

    public init(store: Store, profile: String) { self.store = store; key = "queue.\(profile)" }

    public var items: [Item] {
        get { store.string(key).flatMap { try? JSON(parsing: $0) }?.array?.compactMap(Item.init) ?? [] }
        nonmutating set {
            if newValue.isEmpty { store.remove(key) } else { store.set(JSON.array(newValue.map(\.json)).serialized, for: key) }
        }
    }

    /// At the end, or straight after what plays now; one already there moves.
    public func add(_ item: Item, next: Bool = false) {
        var list = items.filter { $0.id != item.id }
        if next { list.insert(item, at: 0) } else { list.append(item) }
        items = list
    }

    public func remove(_ id: String) { items = items.filter { $0.id != id } }

    public func move(_ id: String, before other: String?) {
        var list = items
        guard id != other, let from = list.firstIndex(where: { $0.id == id }) else { return }
        let item = list.remove(at: from)
        list.insert(item, at: other.flatMap { o in list.firstIndex { $0.id == o } } ?? list.count)
        items = list
    }
}
