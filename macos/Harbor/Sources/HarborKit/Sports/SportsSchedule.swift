import Foundation

/// Answers kept between launches, one file each, in the app's caches.
struct SportsShelf: Sendable {
    let folder: URL?

    func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent(name)) }.flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
    func write<T: Encodable>(_ value: T, _ name: String) {
        guard let folder, let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appendingPathComponent(name), options: .atomic)
    }
}

/// The slices the pages share: what was known is there at once, then each league as it answers
/// (hub-cache.ts `loadSportsSlices`, slice-storage.ts).
public actor SportsSchedule {
    private static let file = "slices.json", keep = 7 * 86_400_000, most = 100

    private var feed: SportsFeed
    private let shelf: SportsShelf
    private var slices: [String: SportsSlice]?
    private var running: [String: Task<[SportsGame], any Error>] = [:]
    private var writing: Task<Void, Never>?

    public init(_ feed: SportsFeed, folder: URL? = nil) { self.feed = feed; shelf = SportsShelf(folder: folder) }

    public func use(_ account: SportsAccount?) { feed.account = account }

    private func known(_ key: String) -> SportsSlice? {
        if slices == nil { slices = shelf.read([String: SportsSlice].self, Self.file) ?? [:] }
        guard let s = slices?[key], (0..<Self.keep).contains(feed.days.now() - s.at) else { return nil }
        return SportsSlice(at: s.at, games: SportsBoard.ofItsDay(key, s.games, feed.days))
    }

    private func save(_ key: String, _ slice: SportsSlice) {
        slices?[key] = slice
        while let all = slices, all.count > Self.most, let old = all.min(by: { $0.value.at < $1.value.at })?.key { slices?[old] = nil }
        guard writing == nil else { return }
        writing = Task {
            try? await Task.sleep(for: .seconds(2))
            writing = nil
            shelf.write(slices ?? [:], Self.file)
        }
    }

    /// Two pages asking for the same league wait for the same answer.
    private func ask(_ key: String) async throws -> [SportsGame] {
        if let task = running[key] { return try await task.value }
        let feed = feed, task = Task { try await feed.slice(key) }
        running[key] = task
        defer { running[key] = nil }
        return try await task.value
    }

    /// `cachedSportsSnapshot`
    public func snapshot(_ keys: [String]) -> SportsSnapshot {
        let now = feed.days.now(), hits = keys.compactMap { k in known(k).map { (k, $0) } }
        var out = SportsSnapshot()
        out.games = SportsBoard.merge(hits.map { SportsBoard.shown($1, fresh: now - $1.at <= SportsBoard.freshFor($0)) }, feed.days)
        out.at = hits.map(\.1.at).min() ?? 0
        out.stale = hits.contains { now - $1.at > SportsBoard.freshFor($0) }
        out.pending = keys.count
        return out
    }

    /// The slices as they come, five asked for at a time. One that fails keeps what it last said.
    /// - maxAge: an answer younger than this isn't asked for again.
    public nonisolated func load(_ keys: [String], maxAge: Int = 0) -> AsyncStream<SportsSnapshot> {
        AsyncStream { stream in
            let task = Task {
                await run(keys, maxAge) { stream.yield($0) }
                stream.finish()
            }
            stream.onTermination = { _ in task.cancel() }
        }
    }

    private func run(_ keys: [String], _ maxAge: Int, _ emit: @Sendable (SportsSnapshot) -> Void) async {
        let now = feed.days.now
        var held: [String: SportsSlice] = [:], fresh = Set<String>(), failed: [String] = [], pending = keys.count
        for key in keys { if let hit = known(key) { held[key] = hit; if now() - hit.at <= SportsBoard.freshFor(key) { fresh.insert(key) } } }
        func publish() {
            var out = SportsSnapshot()
            out.games = SportsBoard.merge(keys.compactMap { k in held[k].map { SportsBoard.shown($0, fresh: fresh.contains(k)) } }, feed.days)
            out.at = held.values.map(\.at).min() ?? 0
            out.stale = held.keys.contains { !fresh.contains($0) }
            out.failed = failed
            out.pending = pending
            emit(out)
        }
        publish()
        let asked = keys.filter { k in held[k].map { maxAge <= 0 || now() - $0.at >= maxAge } ?? true }
        pending = asked.count
        if asked.isEmpty { return publish() }
        await withTaskGroup(of: (String, [SportsGame]?).self) { group in
            var next = 0, last = ContinuousClock.now - .seconds(1)
            func start() { if next < asked.count { let k = asked[next]; next += 1; group.addTask { (k, try? await self.ask(k)) } } }
            for _ in 0..<5 { start() }
            while let (key, games) = await group.next() {
                if Task.isCancelled { group.cancelAll(); return }
                if let games {
                    held[key] = SportsSlice(at: now(), games: games)
                    fresh.insert(key)
                    save(key, held[key]!)
                } else {
                    failed.append(key)
                    fresh.remove(key)
                }
                pending -= 1
                start()
                // A burst of quick answers is one redraw.
                if pending == 0 || .now - last > .milliseconds(80) { publish(); last = .now }
            }
        }
    }
}
