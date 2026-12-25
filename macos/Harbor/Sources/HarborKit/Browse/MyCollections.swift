import Foundation

/// A collection somebody made: a name, and titles in their own order (src/lib/collections.ts).
public struct TitleCollection: Hashable, Sendable, Identifiable {
    public struct Item: Hashable, Sendable, Identifiable {
        public var id: String
        /// "movie", "series" or "manga"
        public var type: String
        public var name: String
        /// Another name the title is known by.
        public var altTitle: String?
        public var poster: String?
        public var addedAt: Int?

        public init(id: String, type: String? = nil, name: String = "", altTitle: String? = nil, poster: String? = nil, addedAt: Int? = nil) {
            self.id = id; self.type = Self.type(type, id); self.name = name; self.altTitle = altTitle; self.poster = poster; self.addedAt = addedAt
        }

        public init(_ m: Meta) { self.init(id: m.id, type: m.type, name: m.name, poster: m.poster) }

        /// The title to open. There is no page for a manga.
        public var meta: Meta? { type == "manga" ? nil : Meta(id: id, type: type, name: name, poster: poster) }

        private static func type(_ type: String?, _ id: String) -> String {
            switch type {
            case "series", "tv", "anime": "series"
            case "movie": "movie"
            case "manga": "manga"
            default: ["kitsu:", "mal:", "anilist:", "anidb:"].contains(where: id.lowercased().startsWith) || id.contains(":tv:") || id.contains(":series:") ? "series" : "movie"
            }
        }
    }

    public var id: String
    public var name: String
    public var description: String?
    public var coverImage: String?
    public var bgImage: String?
    public var tags: [String]
    /// Its cards are numbered 1, 2, 3.
    public var numbered: Bool
    public var items: [Item]
    public var createdAt: Int
    public var updatedAt: Int

    public init(
        id: String = "", name: String = "", description: String? = nil, coverImage: String? = nil, bgImage: String? = nil, tags: [String] = [],
        numbered: Bool = false, items: [Item] = [], createdAt: Int = 0, updatedAt: Int = 0
    ) {
        self.id = id; self.name = name; self.description = description; self.coverImage = coverImage; self.bgImage = bgImage; self.tags = tags
        self.numbered = numbered; self.items = items; self.createdAt = createdAt; self.updatedAt = updatedAt
    }

    public func contains(_ itemId: String) -> Bool { items.contains { $0.id == itemId } }

    /// As stored; nil for what isn't a collection. `files`: its pictures may be files of the app's own.
    init?(json: JSON, files: Bool = false) {
        guard let o = json.object, let id = o.string("id"), let name = o.string("name") else { return nil }
        var tags: [String] = []
        for t in o.array("tags")?.compactMap(\.string) ?? [] where tags.count < MyCollections.mostTags {
            let t = MyCollections.tag(t)
            if !t.isEmpty, !tags.contains(where: { $0.lowercased() == t.lowercased() }) { tags.append(t) }
        }
        // An image kept by a server has an address relative to it; there is no such server now.
        func image(_ k: String) -> String? { o.string(k).flatMap { i in (files ? ["https:", "http:", "data:", "file:"] : ["https:", "http:", "data:"]).contains(where: i.startsWith) ? i : nil } }
        self.init(
            id: id, name: name, description: o.string("description"), coverImage: image("coverImage"), bgImage: image("bgImage"), tags: tags,
            numbered: o.bool("numbered") == true,
            items: (o.array("items") ?? []).compactMap { e in
                guard let i = e.object, let id = i.string("id") else { return nil }
                let type = i.string("type")
                return Item(id: id, type: type == "series" || type == "manga" ? type : "movie", name: i.string("name") ?? "", altTitle: i.string("altTitle"), poster: i.string("poster"), addedAt: i.int("addedAt"))
            },
            createdAt: o.int("createdAt") ?? 0, updatedAt: o.int("updatedAt") ?? 0)
    }
}

/// The collections kept on this Mac: read, made and edited. They are shared by the profiles, or a
/// profile's own when its settings are, and kept as the released app keeps them. An edit changes
/// what it is about and nothing else in the document, whatever a later version put there; a
/// document that can't be read is never written over.
public final class MyCollections: Sendable {
    public enum Failure: Error, Hashable, Sendable {
        /// The stored document isn't one.
        case unreadable
        /// There is no such collection, or title in it.
        case missing
        /// As many collections, titles or tags as there may be.
        case full
        /// It needs a name, or a title an id.
        case invalid
        /// The page has as many rows as it takes.
        case pageFull
        /// It couldn't be written down.
        case unsaved
    }

    public enum Change: Hashable, Sendable { case added, alreadyThere, moved, removed, updated, unchanged }

    public static let most = 24
    public static let mostItems = 100
    public static let longestName = 80
    public static let longestDescription = 500
    public static let mostTags = 8
    public static let longestTag = 24

    static let sharedKey = "harbor.collections.v1"

    private let store: Store
    private let key: String
    private let now: @Sendable () -> Int
    private let newId: @Sendable () -> String
    private let turn = Locked(())
    private let pictures: CollectionPictures?

    /// `pictures` keeps chosen pictures as files, where a stored value has to be small.
    /// `profile` for a profile whose settings are its own (`settingsLinked` false); without one,
    /// the collections the profiles share.
    public init(_ store: Store, profile: String? = nil, now: @escaping @Sendable () -> Int = nowMs, newId: @escaping @Sendable () -> String = { UUID().uuidString.lowercased() }, pictures: CollectionPictures? = nil) {
        self.store = store; self.now = now; self.newId = newId; self.pictures = pictures
        key = profile.map(Self.key) ?? Self.sharedKey
    }

    private static func key(_ profile: String) -> String { "harbor.collections.\(profile)" }

    /// The profile is gone. The pictures in its collections go with `CollectionPictures.tidy`.
    public static func forget(_ store: Store, profile: String) { store.remove(key(profile)) }

    public static func tag(_ raw: String) -> String {
        String(decoding: raw.split(whereSeparator: \.isWhitespace).joined(separator: " ").filter { $0 != "<" && $0 != ">" }.utf16.prefix(longestTag), as: UTF16.self)
    }

    private static func cut(_ s: String, _ most: Int) -> String { String(decoding: s.trimmed.utf16.prefix(most), as: UTF16.self) }

    // MARK: Reading

    /// Last edited first.
    public var all: [TitleCollection] { ((try? stored()) ?? []).compactMap(read).stableSorted { $0.updatedAt > $1.updatedAt } }

    public func collection(_ id: String) -> TitleCollection? { all.first { $0.id == id } }

    private func read(_ j: JSON) -> TitleCollection? { TitleCollection(json: pictures?.shown(j) ?? j, files: pictures != nil) }

    /// The collections a title is in.
    public func containing(_ itemId: String) -> Set<String> { Set(all.filter { $0.contains(itemId) }.map(\.id)) }

    /// A profile that never edited them sees the shared ones; its first edit makes them its own.
    private func stored() throws(Failure) -> [JSON] {
        guard let text = store.string(key) ?? store.string(Self.sharedKey) else { return [] }
        guard let list = (try? JSON(parsing: text))?.array else { throw .unreadable }
        return list
    }

    // MARK: From a friend

    func has(from handle: String, id: String) -> Bool { ((try? stored()) ?? []).contains { $0.object?.string("sourceHandle") == handle && $0.object?.string("sourceId") == id } }

    func note(_ id: String, from handle: String, source: String, numbered: Bool) throws(Failure) {
        try edit(id) { o in
            o["sourceHandle"] = .string(handle); o["sourceId"] = .string(source)
            if numbered { o["numbered"] = true }
            return .updated
        }
    }

    // MARK: Editing

    private func edit<T>(_ change: (inout [JSON]) throws(Failure) -> (T, Bool)) throws(Failure) -> T {
        // `Locked` gives its closure's value back, so a failure comes out as one.
        let r: Result<T, Failure> = turn.withLock { _ in
            do throws(Failure) {
                var list = try stored()
                let (out, changed) = try change(&list)
                if changed { try write(list) }
                return .success(out)
            } catch { return .failure(error) }
        }
        return try r.get()
    }

    private func write(_ list: [JSON]) throws(Failure) {
        guard let pictures else { return store.set(JSON.array(list).serialized, for: key) }
        var small: [JSON] = []
        for c in list { small.append(try pictures.kept(c)) }
        let text = JSON.array(small).serialized
        // Said as kept and gone at the next start, otherwise.
        guard text.utf8.count <= CollectionPictures.mostStored else { throw .unsaved }
        store.set(text, for: key)
    }

    /// Changes one collection's stored fields; `change` says what came of it.
    @discardableResult
    private func edit(_ id: String, _ change: (inout JSON.Object) throws(Failure) -> Change) throws(Failure) -> Change {
        try edit { list throws(Failure) in
            guard let i = list.firstIndex(where: { $0.object?.string("id") == id }), var o = list[i].object else { throw .missing }
            let done = try change(&o)
            if done == .unchanged || done == .alreadyThere { return (done, false) }
            o["updatedAt"] = JSON(now())
            list[i] = .object(o)
            return (done, true)
        }
    }

    private static func items(_ o: JSON.Object) -> [JSON] { o.array("items") ?? [] }
    private static func at(_ id: String, _ items: [JSON]) -> Int? { items.firstIndex { $0.object?.string("id") == id } }

    private func item(_ i: TitleCollection.Item) -> JSON {
        var o: JSON.Object = ["id": .string(i.id), "type": .string(i.type), "name": .string(i.name)]
        if let a = i.altTitle { o["altTitle"] = .string(a) }
        if let p = i.poster { o["poster"] = .string(p) }
        if let t = i.addedAt { o["addedAt"] = JSON(t) }
        return .object(o)
    }

    /// A new collection, with titles in it if there are any already; its id.
    public func create(_ name: String, items: [TitleCollection.Item] = [], description: String = "") throws(Failure) -> String {
        let id = newId()
        try save(TitleCollection(id: id, name: name, description: description, items: items), isNew: true)
        return id
    }

    /// What the editor saves, in one step: the collection of this id is made, or its fields
    /// replaced (`saveCollectionDraft`). A title already in it keeps what is stored with it.
    public func save(_ draft: TitleCollection) throws(Failure) { try save(draft, isNew: false) }

    private func save(_ draft: TitleCollection, isNew: Bool) throws(Failure) {
        let name = Self.cut(draft.name, Self.longestName)
        guard !name.isEmpty, !draft.id.isBlank, draft.items.allSatisfy({ !$0.id.isBlank }) else { throw .invalid }
        if isNew, draft.items.count > Self.mostItems { throw .full }
        try edit { list throws(Failure) in
            let i = list.firstIndex { $0.object?.string("id") == draft.id }
            if i == nil, list.count >= Self.most { throw .full }
            var o = i.flatMap { list[$0].object } ?? ["id": .string(draft.id)]
            let had = Self.items(o)
            o["name"] = .string(name)
            Self.put(&o, "description", draft.description.map { Self.cut($0, Self.longestDescription) })
            var ids = Set<String>()
            o["items"] = .array(draft.items.filter { ids.insert($0.id).inserted }.prefix(Self.mostItems).map { n in
                let new = item(n)
                return Self.at(n.id, had).flatMap { had[$0].object }.map { .object($0.merging(new.object!)) } ?? new
            })
            let tags = draft.tags.map(Self.tag).filter { !$0.isEmpty }
            o["tags"] = tags.isEmpty ? nil : .array(tags.prefix(Self.mostTags).map(JSON.string))
            o["numbered"] = draft.numbered ? true : nil
            // An image this build can't show comes back from the editor as none: it stays.
            let was = i.flatMap { read(list[$0]) }
            if was == nil || was?.coverImage != draft.coverImage { Self.put(&o, "coverImage", draft.coverImage) }
            if was == nil || was?.bgImage != draft.bgImage { Self.put(&o, "bgImage", draft.bgImage) }
            let t = now()
            if o["createdAt"] == nil { o["createdAt"] = JSON(t) }
            o["updatedAt"] = JSON(t)
            if let i { list[i] = .object(o) } else { list.append(.object(o)) }
            return ((), true)
        }
    }

    private static func put(_ o: inout JSON.Object, _ key: String, _ value: String?) { o[key] = value?.nilIfBlank.map(JSON.string) }

    /// `description` nil leaves it as it is; a blank one takes it off.
    @discardableResult
    public func rename(_ id: String, _ name: String, description: String? = nil) throws(Failure) -> Change {
        let name = Self.cut(name, Self.longestName)
        guard !name.isEmpty else { throw .invalid }
        return try edit(id) { o in
            let before = o
            o["name"] = .string(name)
            if let d = description { Self.put(&o, "description", Self.cut(d, Self.longestDescription)) }
            return o == before ? .unchanged : .updated
        }
    }

    /// `pages` drops its rows too: `CollectionRows.purge`.
    /// What it gives back is the collection as it was stored, for `putBack`.
    @discardableResult
    public func delete(_ id: String) throws(Failure) -> JSON {
        try edit { list throws(Failure) in
            guard let i = list.firstIndex(where: { $0.object?.string("id") == id }) else { throw .missing }
            return (list.remove(at: i), true)
        }
    }

    /// Just as it was before `delete`, times and all.
    public func putBack(_ stored: JSON) throws(Failure) {
        guard let id = stored.object?.string("id") else { throw .invalid }
        try edit { list throws(Failure) in
            if list.contains(where: { $0.object?.string("id") == id }) { return ((), false) }
            if list.count >= Self.most { throw .full }
            list.append(stored)
            return ((), true)
        }
    }

    @discardableResult
    public func add(_ i: TitleCollection.Item, to id: String) throws(Failure) -> Change {
        guard !i.id.isBlank else { throw .invalid }
        return try edit(id) { o throws(Failure) in
            let items = Self.items(o)
            if Self.at(i.id, items) != nil { return .alreadyThere }
            if items.count >= Self.mostItems { throw .full }
            o["items"] = .array(items + [item(i)])
            return .added
        }
    }

    @discardableResult
    public func remove(_ itemId: String, from id: String) throws(Failure) -> Change {
        try edit(id) { o in
            let items = Self.items(o)
            guard Self.at(itemId, items) != nil else { return .unchanged }
            o["items"] = .array(items.filter { $0.object?.string("id") != itemId })
            return .removed
        }
    }

    /// A title taken out, as it was stored, and where it stood.
    public struct Taken: Hashable, Sendable { let item: JSON; let at: Int; let after: String? }

    public func take(_ itemId: String, from id: String) throws(Failure) -> Taken {
        var out: Taken?
        try edit(id) { o throws(Failure) in
            var items = Self.items(o)
            guard let at = Self.at(itemId, items) else { throw .missing }
            out = Taken(item: items.remove(at: at), at: at, after: at > 0 ? items[at - 1].object?.string("id") : nil)
            o["items"] = .array(items)
            return .removed
        }
        guard let out else { throw .missing }
        return out
    }

    /// Back behind the title it followed; everything else stays as it is now.
    @discardableResult
    public func putBack(_ t: Taken, in id: String) throws(Failure) -> Change {
        try edit(id) { o throws(Failure) in
            var items = Self.items(o)
            if let i = t.item.object?.string("id"), Self.at(i, items) != nil { return .alreadyThere }
            if items.count >= Self.mostItems { throw .full }
            items.insert(t.item, at: t.after.flatMap { Self.at($0, items) }.map { $0 + 1 } ?? min(t.at, items.count))
            o["items"] = .array(items)
            return .added
        }
    }

    /// From one collection to another, with all that is stored with it. One the other has already
    /// only leaves the first.
    @discardableResult
    public func move(_ itemId: String, from: String, to: String) throws(Failure) -> Change {
        try edit { list throws(Failure) in
            guard let a = list.firstIndex(where: { $0.object?.string("id") == from }), let b = list.firstIndex(where: { $0.object?.string("id") == to }),
                  var source = list[a].object, var target = list[b].object, let at = Self.at(itemId, Self.items(source)) else { throw .missing }
            if a == b { return (.unchanged, false) }
            let there = Self.items(target)
            if Self.at(itemId, there) == nil {
                if there.count >= Self.mostItems { throw .full }
                target["items"] = .array(there + [Self.items(source)[at]])
                target["updatedAt"] = JSON(now())
            }
            source["items"] = .array(Self.items(source).filter { $0.object?.string("id") != itemId })
            source["updatedAt"] = JSON(now())
            list[a] = .object(source)
            list[b] = .object(target)
            return (.moved, true)
        }
    }

    /// Corrects one title in place (a fixed match); another that already has the new id goes.
    @discardableResult
    public func update(_ itemId: String, in id: String, id newId: String? = nil, name: String? = nil, altTitle: String? = nil, poster: String? = nil) throws(Failure) -> Change {
        try edit(id) { o throws(Failure) in
            let items = Self.items(o)
            guard let at = Self.at(itemId, items), var i = items[at].object else { throw .missing }
            for (k, v) in [("id", newId), ("name", name), ("altTitle", altTitle), ("poster", poster)] { if let v { i[k] = .string(v) } }
            let final = newId ?? itemId
            o["items"] = .array(items.enumerated().filter { $0.offset == at || $0.element.object?.string("id") != final }.map { $0.offset == at ? .object(i) : $0.element })
            return .updated
        }
    }

    /// Titles not named keep their order, after the named ones.
    @discardableResult
    public func reorder(_ id: String, _ order: [String]) throws(Failure) -> Change {
        try edit(id) { o in
            var rest = Self.items(o), next: [JSON] = []
            for i in order { if let at = Self.at(i, rest) { next.append(rest.remove(at: at)) } }
            next += rest
            if next == Self.items(o) { return .unchanged }
            o["items"] = .array(next)
            return .updated
        }
    }

    @discardableResult
    public func clear(_ id: String) throws(Failure) -> Change {
        try edit(id) { o in
            if Self.items(o).isEmpty { return .unchanged }
            o["items"] = []
            return .removed
        }
    }

    @discardableResult
    public func addTag(_ raw: String, to id: String) throws(Failure) -> Change {
        let tag = Self.tag(raw)
        guard !tag.isEmpty else { throw .invalid }
        return try edit(id) { o throws(Failure) in
            let tags = o.strings("tags") ?? []
            if tags.contains(where: { $0.lowercased() == tag.lowercased() }) { return .alreadyThere }
            if tags.count >= Self.mostTags { throw .full }
            o["tags"] = .array((tags + [tag]).map(JSON.string))
            return .added
        }
    }

    @discardableResult
    public func removeTag(_ tag: String, from id: String) throws(Failure) -> Change {
        try edit(id) { o in
            let tags = o.strings("tags") ?? []
            let left = tags.filter { $0.lowercased() != tag.lowercased() }
            if left.count == tags.count { return .unchanged }
            o["tags"] = left.isEmpty ? nil : .array(left.map(JSON.string))
            return .removed
        }
    }

    @discardableResult
    public func number(_ id: String, _ on: Bool) throws(Failure) -> Change {
        try edit(id) { o in
            if (o.bool("numbered") == true) == on { return .unchanged }
            o["numbered"] = on ? true : nil
            return .updated
        }
    }

    /// The pictures: an address, or a `data:` one; nil takes it off.
    public func setCover(_ id: String, _ image: String?) throws(Failure) { try edit(id) { o in Self.put(&o, "coverImage", image); return .updated } }
    public func setBackground(_ id: String, _ image: String?) throws(Failure) { try edit(id) { o in Self.put(&o, "bgImage", image); return .updated } }
}

/// Which collections are rows on which page (page-collection-rows.ts), six a page.
public final class CollectionRows: Sendable {
    public enum Page: String, CaseIterable, Sendable { case home, movies, shows, anime }

    public static let most = 6
    static let key = "harbor.pagecollrows.v1"
    private let store: Store
    private let turn = Locked(())

    public init(_ store: Store) { self.store = store }

    /// The rows of a page among `known`, the collections there are. Another profile's, or one that
    /// is gone, takes no place from the six, just as in `set`.
    public func ids(_ page: Page, of known: [String]) -> [String] {
        let known = Set(known)
        var seen = Set<String>()
        return Array(kept(page).filter { known.contains($0) && seen.insert($0).inserted }.prefix(Self.most))
    }

    public func pages(with id: String) -> Set<Page> { Set(Page.allCases.filter { kept($0).contains(id) }) }

    /// No room on the page for one more; one that is there already may stay.
    public func isFull(_ page: Page, for id: String, of known: [String]) -> Bool {
        !kept(page).contains(id) && kept(page).filter(known.contains).count >= Self.most
    }

    /// Whether `set` would put it on all of these, asked before anything else is written.
    public func check(_ id: String, on pages: Set<Page>, known: [String]) throws(MyCollections.Failure) {
        _ = try checked()
        if pages.contains(where: { isFull($0, for: id, of: known) }) { throw .pageFull }
    }

    private func checked() throws(MyCollections.Failure) -> JSON.Object {
        let o = try stored()
        for p in Page.allCases {
            guard let v = o[p.rawValue] else { continue }
            guard let list = v.array, list.allSatisfy({ $0.string?.nilIfBlank != nil }), Set(list).count == list.count else { throw .unreadable }
        }
        return o
    }

    private func kept(_ page: Page) -> [String] { ((try? stored())?.array(page.rawValue) ?? []).compactMap(\.string) }

    private func stored() throws(MyCollections.Failure) -> JSON.Object {
        guard let text = store.string(Self.key) else { return JSON.Object() }
        guard let o = (try? JSON(parsing: text))?.object else { throw .unreadable }
        return o
    }

    /// Puts a collection on a page or takes it off. `known` are the collections there are: one
    /// that is gone, or another profile's, takes no place from the six.
    @discardableResult
    public func set(_ id: String, on page: Page, _ present: Bool, known: [String]) throws(MyCollections.Failure) -> MyCollections.Change {
        guard known.contains(id) else { throw .missing }
        let r: Result<MyCollections.Change, MyCollections.Failure> = turn.withLock { _ in
            do throws(MyCollections.Failure) {
                var o = try checked()
                let list = o.strings(page.rawValue) ?? []
                if list.contains(id) == present { return .success(present ? .alreadyThere : .unchanged) }
                if present, list.filter(known.contains).count >= Self.most { throw .pageFull }
                o[page.rawValue] = .array((present ? list + [id] : list.filter { $0 != id }).map(JSON.string))
                store.set(JSON.object(o).serialized, for: Self.key)
                return .success(present ? .added : .removed)
            } catch { return .failure(error) }
        }
        return try r.get()
    }

    /// Off every page, with the collection itself.
    public func purge(_ id: String) {
        turn.withLock { _ in
            guard var o = try? stored() else { return }
            var changed = false
            for p in Page.allCases {
                guard let list = o.array(p.rawValue), list.contains(.string(id)) else { continue }
                o[p.rawValue] = .array(list.filter { $0 != .string(id) })
                changed = true
            }
            if changed { store.set(JSON.object(o).serialized, for: Self.key) }
        }
    }
}

extension Browsing {
    /// A collection as this viewer may see it.
    public func allowed(_ c: TitleCollection) async -> TitleCollection {
        var c = c
        c.items = await gate.filter(c.items) { ($0.id, $0.type) }
        return c
    }

    /// The rows of the collections put on a page, for `movies(lead:)`, `shows(lead:)` and `anime(own:)`.
    public func rows(_ page: CollectionRows.Page, _ rows: CollectionRows, _ collections: MyCollections) -> [RowSpec] {
        let all = Dictionary(collections.all.map { ($0.id, $0) }) { a, _ in a }
        return rows.ids(page, of: Array(all.keys)).compactMap { all[$0] }.filter { !$0.items.isEmpty }.map { c in
            RowSpec("collection-\(c.id)", c.name, ranked: c.numbered, own: true, pages: false) { [gate] _ in await gate.allowed(c.items.compactMap(\.meta)) }
        }
    }
}
