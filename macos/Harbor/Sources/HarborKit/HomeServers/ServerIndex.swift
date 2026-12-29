import Foundation

/// What each server has, as last read: a file for each, so its titles are still there while it is
/// off (index-store.ts). Beside them, which title an item was said to be by hand.
public actor ServerIndex {
    private let folder: URL
    private var held: [String: [String: ServerItem]] = [:]
    private var said: [String: ServerIdentity]?

    public init(folder: URL) { self.folder = folder }

    private func file(_ connection: String) -> URL {
        folder.appending(path: "items-\(connection.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }).json")
    }
    private var saidFile: URL { folder.appending(path: "matches.json") }

    private func load(_ connection: String) -> [String: ServerItem] {
        if let h = held[connection] { return h }
        let list = (try? Data(contentsOf: file(connection))).flatMap { try? JSONDecoder().decode([ServerItem].self, from: $0) } ?? []
        let map = Dictionary(list.map { ($0.id, $0) }) { $1 }
        held[connection] = map
        return map
    }

    private var matches: [String: ServerIdentity] {
        if let said { return said }
        let read = (try? Data(contentsOf: saidFile)).flatMap { try? JSONDecoder().decode([String: ServerIdentity].self, from: $0) } ?? [:]
        said = read
        return read
    }

    public func items(_ connections: [String]) -> [ServerItem] {
        let matches = matches
        return connections.flatMap { c in
            load(c).values.sorted { $0.id < $1.id }.map { item in
                guard var to = matches[item.key] else { return item }
                to.season = to.season ?? item.identity.season
                to.episode = to.episode ?? item.identity.episode
                to.episodeEnd = to.episodeEnd ?? item.identity.episodeEnd
                var out = item
                out.identity = to
                return out
            }
        }
    }

    public func item(_ id: String, of connection: String) -> ServerItem? { load(connection)[id] }

    func put(_ items: [ServerItem], dropping: Set<String> = [], of connection: String) {
        var map = load(connection)
        for i in items { map[i.id] = i }
        for id in dropping { map[id] = nil }
        held[connection] = map
    }

    func keep(_ connection: String) {
        write(Array((held[connection] ?? [:]).values), to: file(connection))
    }

    /// The items of one title are said to be `identity` from now on.
    public func match(_ keys: [String], _ identity: ServerIdentity) {
        var all = matches
        for k in keys { all[k] = identity }
        said = all
        write(all, to: saidFile)
    }

    public func remove(_ connection: String) {
        held[connection] = nil
        try? FileManager.default.removeItem(at: file(connection))
        let left = matches.filter { !$0.key.hasPrefix("\(connection):") }
        if left.count != matches.count { said = left; write(left, to: saidFile) }
    }

    private func write(_ value: some Encodable, to file: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(value) { try? d.write(to: file, options: .atomic) }
    }
}

// MARK: Reading a server (sync.ts)

public struct ServerSyncStep: Hashable, Sendable {
    public var library: String?
    public var processed = 0
    public var total = 0

    public init(library: String? = nil, processed: Int = 0, total: Int = 0) { self.library = library; self.processed = processed; self.total = total }
}

public struct ServerSync: Sendable {
    let way: ServerWay
    let index: ServerIndex
    let connections: ServerConnections

    public init(way: ServerWay, index: ServerIndex, connections: ServerConnections) { self.way = way; self.index = index; self.connections = connections }

    /// Reads all of it, and writes on the connection how that went. A server that fails keeps what
    /// was known of it.
    @discardableResult
    public func run(_ c: ServerConnection, now: @Sendable () -> Int = nowMs, step: @Sendable (ServerSyncStep) -> Void = { _ in }) async -> ServerError? {
        do {
            let message = try await read(c, step)
            let at = now()
            connections.update(c.id, profile: c.profile) { $0.lastSyncAt = at; $0.lastSync = .init(ok: true, message: message, at: at) }
            // Taken off while it was read: nothing of it stays.
            if connections.find(c.id, profile: c.profile) == nil { await index.remove(c.id) }
            return nil
        } catch is CancellationError {
            return nil
        } catch {
            let why = ServerError.of(error), at = now()
            Log.data.info("a home server wasn't read: \(String(describing: why), privacy: .public)")
            connections.update(c.id, profile: c.profile) { $0.lastSync = .init(ok: false, message: why.text, at: at) }
            return why
        }
    }

    private func read(_ c: ServerConnection, _ step: @Sendable (ServerSyncStep) -> Void) async throws -> String {
        step(ServerSyncStep())
        let adapter = way.adapter(c)
        let libraries = try await adapter.libraries(c), wanted = c.libraries
        var removed = 0
        for library in libraries where wanted?.contains(library.id) ?? true {
            var seen = Set<String>(), cursor: String?, done = 0, total = 0
            step(ServerSyncStep(library: library.name))
            repeat {
                try Task.checkCancellation()
                let page = try await adapter.page(c, library, cursor: cursor)
                await index.put(page.items, of: c.id)
                seen.formUnion(page.items.map(\.id))
                (done, total, cursor) = (page.processed, page.total, page.cursor)
                step(ServerSyncStep(library: library.name, processed: done, total: total))
            } while cursor != nil
            // Only a list read to its end says what is gone.
            guard done >= total else { continue }
            let stale = Set(await index.items([c.id]).filter { $0.libraryId == library.id && !seen.contains($0.id) }.map(\.id))
            if !stale.isEmpty { await index.put([], dropping: stale, of: c.id); removed += stale.count }
        }
        // A library no longer read, or no longer there, leaves with its titles.
        let kept = Set(libraries.map(\.id)).intersection(wanted ?? libraries.map(\.id))
        let left = Set(await index.items([c.id]).filter { !kept.contains($0.libraryId) }.map(\.id))
        if !left.isEmpty { await index.put([], dropping: left, of: c.id); removed += left.count }

        // An episode goes by its show's ids.
        let all = await index.items([c.id])
        let shows = Dictionary(all.filter { $0.kind == .series }.map { ($0.id, $0.identity) }) { a, _ in a }
        await index.put(all.compactMap { item in
            guard item.kind == .episode, let show = item.parentId.flatMap({ shows[$0] }) else { return nil }
            var out = item
            out.identity = ServerIdentity(tmdbId: show.tmdbId, imdbId: show.imdbId, tvdbId: show.tvdbId, season: item.identity.season,
                                          episode: item.identity.episode, episodeEnd: item.identity.episodeEnd)
            return out
        }, of: c.id)
        await index.keep(c.id)
        return Self.summary(await index.items([c.id]), removed: removed)
    }

    /// Kept in the words the current app writes there, which it shows as they are.
    static func summary(_ items: [ServerItem], removed: Int) -> String {
        let titles = ServerTitle.group(items)
        let movies = titles.count { $0.kind == .movie }
        return [
            "\(movies) movies", "\(titles.count - movies) shows", "\(items.count { $0.kind == .episode }) episodes", "\(items.reduce(0) { $0 + $1.versions.count }) versions",
            "\(max(0, items.count { $0.kind == .movie || $0.kind == .series } - titles.count)) duplicates", "\(titles.count { !$0.identity.isKnown }) unmatched", "\(removed) removed",
        ].joined(separator: " · ")
    }
}
