import Foundation
import HarborKit
import Observation

/// The active profile's own servers: which there are, whether they answer, and what they have.
@MainActor
@Observable
final class HomeServers {
    enum Health { case checking, active, inactive }

    private(set) var connections: [ServerConnection] = []
    private(set) var health: [String: Health] = [:]
    /// Each server's libraries, as it last answered.
    private(set) var libraries: [String: [ServerLibrary]] = [:]
    private(set) var syncing: [String: ServerSyncStep] = [:]
    private(set) var items: [ServerItem] = []
    private(set) var titles: [ServerTitle] = []
    /// Changes with `items`: telling two lists of thousands apart takes longer.
    private(set) var revision = 0
    /// What is known has been read from the disk.
    private(set) var ready = false

    @ObservationIgnored let store: ServerConnections
    @ObservationIgnored let way: ServerWay
    @ObservationIgnored let index: ServerIndex
    @ObservationIgnored private let sync: ServerSync
    @ObservationIgnored private var profile: String?
    @ObservationIgnored private var runner: Task<Void, Never>?
    @ObservationIgnored private var shownAt = Date.distantPast
    /// What is being said to the servers as a player goes away; quitting waits for it a moment.
    @ObservationIgnored var leaving: Task<Void, Never>?
    @ObservationIgnored private var probes: [String: Task<Bool, Never>] = [:]
    /// "Every launch" is once, however often the profile is left and come back to.
    @ObservationIgnored private var launched: Set<String> = []

    init(store: Store, secrets: Store) {
        self.store = ServerConnections(store: store, secrets: secrets)
        way = ServerWay(self.store)
        index = ServerIndex(folder: AppPaths.support.appending(path: "home-servers", directoryHint: .isDirectory))
        sync = ServerSync(way: way, index: index, connections: self.store)
    }

    var enabled: [ServerConnection] { connections.filter(\.enabled) }

    // MARK: Whose they are

    /// Another profile, or none, from now on.
    func use(_ id: String?) {
        guard id != profile else { return }
        runner?.cancel()
        runner = nil
        profile = id
        health = [:]
        items = []
        titles = []
        ready = false
        reload()
        guard id != nil, !connections.isEmpty else { ready = true; return }
        Task { await readItems() }
        keepFresh()
    }

    private func reload() {
        connections = profile.map(store.of) ?? []
        let way = way, doors = connections.map { c in ("\(c.origin)/", { @Sendable (url: String) in await way.picture(c, url) }) }
        ImageCache.shared.doors.withLock { $0 = Dictionary(doors) { a, _ in a } }
    }

    func picture(_ path: String?, on connection: String?) -> String? {
        connections.first { $0.id == connection }.flatMap { ServerWay.address($0, picture: path) }
    }

    func readItems() async {
        let of = profile, list = await index.items(enabled.map(\.id))
        let grouped = await Task.detached(priority: .userInitiated) { ServerTitle.group(list) }.value
        guard of == profile else { return }
        items = list
        titles = grouped
        revision += 1
        ready = true
    }

    /// Right after the profile is chosen, its servers' lists may still be coming off the disk.
    func settled() async {
        for _ in 0..<40 where !ready { try? await Task.sleep(for: .milliseconds(50)) }
    }

    // MARK: Keeping its list good

    /// Reads each server again when its schedule says so (App.tsx), looking now and then.
    private func keepFresh() {
        runner?.cancel()
        guard !connections.isEmpty else { return }
        runner = Task { [weak self] in
            var wait = 2.5
            while (try? await Task.sleep(for: .seconds(wait))) != nil {
                guard let self else { return }
                let now = nowMs()
                for c in connections where c.syncDue(now: now) && (c.refresh != .launch || launched.insert(c.id).inserted) { await read(c) }
                wait = Self.pause(connections, now: nowMs())
            }
        }
    }

    /// Until the next one is due, in seconds.
    static func pause(_ list: [ServerConnection], now: Int) -> Double {
        let next = list.compactMap { c in c.refreshMs.map { (c.lastSyncAt ?? 0) + $0 - now } }.min() ?? .max
        return Double(min(max(next, 30_000), 900_000)) / 1000
    }

    /// Reads one server now. Nothing twice at once.
    func read(_ c: ServerConnection) async {
        guard let c = store.find(c.id, profile: c.profile), syncing[c.id] == nil else { return }
        syncing[c.id] = ServerSyncStep()
        let why = await sync.run(c, step: { step in Task { @MainActor [weak self] in await self?.reached(step, of: c.id) } })
        syncing[c.id] = nil
        guard profile == c.profile else { return }
        reload()
        health[c.id] = why == nil ? .active : .inactive
        if why == nil, libraries[c.id] == nil { Task { await probe(c) } }
        await readItems()
    }

    /// Titles show as they come, now and then, so a new server's page isn't bare until its end.
    private func reached(_ step: ServerSyncStep, of id: String) async {
        guard syncing[id] != nil else { return }
        syncing[id] = step
        guard Date().timeIntervalSince(shownAt) > 1.5 else { return }
        shownAt = Date()
        await readItems()
    }

    func readAll() async {
        await withTaskGroup(of: Void.self) { group in for c in enabled { group.addTask { await self.read(c) } } }
    }

    // MARK: Whether they answer

    /// Asked while a page shows it, every half minute.
    func watchHealth() async {
        while !Task.isCancelled {
            await probeAll()
            try? await Task.sleep(for: .seconds(30))
        }
    }

    func probeAll() async {
        await withTaskGroup(of: Void.self) { group in for c in enabled { group.addTask { _ = await self.probe(c) } } }
    }

    @discardableResult
    func probe(_ c: ServerConnection) async -> Bool {
        guard c.enabled else { return false }
        if let going = probes[c.id] { return await going.value }
        if health[c.id] == nil { health[c.id] = .checking }
        let way = way
        let task = Task { [weak self] in
            let found = try? await way.adapter(c).libraries(c)
            guard let self, profile == c.profile else { return found != nil }
            if let found { libraries[c.id] = found }
            health[c.id] = found == nil ? .inactive : .active
            return found != nil
        }
        probes[c.id] = task
        defer { probes[c.id] = nil }
        return await task.value
    }

    func state(_ c: ServerConnection) -> Health { c.enabled ? health[c.id] ?? .checking : .inactive }

    // MARK: Changes

    func change(_ c: ServerConnection, _ how: (inout ServerConnection) -> Void) {
        store.update(c.id, profile: c.profile, how)
        reload()
        keepFresh()
        if let now = connections.first(where: { $0.id == c.id }), now.enabled != c.enabled {
            Task { await readItems(); await probe(now) }
        }
    }

    /// Reads other libraries of a server from now on; nil for all of them.
    func choose(_ libraries: [String]?, of c: ServerConnection) {
        change(c) { $0.libraries = libraries }
        Task { await read(c) }
    }

    func add(_ c: ServerConnection, token: String?) {
        store.save(c, token: token)
        reload()
        health[c.id] = .active
        keepFresh()
        Task { await read(c) }
    }

    func remove(_ c: ServerConnection) async {
        store.remove(c.id, profile: c.profile)
        await index.remove(c.id)
        reload()
        await readItems()
    }

    /// A removed profile's servers go with it.
    func forget(_ profiles: Set<String>) async {
        for p in profiles { for id in store.removeAll(of: p) { await index.remove(id) } }
    }

    // MARK: Playing

    /// The way to a copy's file, as it is or converted by the server. The copy was picked a while
    /// ago: it has to be there still, on the same server under the same sign-in (context-copy.ts).
    func open(_ copy: ServerCopy, quality: ServerQuality? = nil, startMs: Int) async throws -> HomePlay {
        func now() -> ServerConnection? { store.find(copy.connection.id, profile: copy.connection.profile).flatMap { $0.enabled && $0.isSame(as: copy.connection) ? $0 : nil } }
        guard let c = now(), let item = await index.items([c.id]).first(where: { $0.id == copy.item.id }), item.versions.contains(where: { $0.id == copy.version.id }) else { throw ServerError.changed }
        // Else the player would open on nothing.
        if health[c.id] == .inactive, await !probe(c) { throw ServerError.unreachable }
        let playback = try await way.adapter(c).playback(c, item, version: copy.version.id, quality: quality ?? c.quality, startMs: startMs, session: nil)
        guard now() != nil else { throw ServerError.changed }
        var here = copy
        here.connection = c
        here.item.progress = item.progress
        return HomePlay(copy: here, playback: playback)
    }

    /// The way to the file a kept address names, asked for again each time a download begins.
    func file(at address: String) async throws -> ServerFile {
        guard let p = ServerCopy.parts(of: address), let c = store.find(p.connection), c.enabled,
              let item = await index.items([c.id]).first(where: { $0.id == p.item }) else { throw ServerError.changed }
        return try way.adapter(c).file(c, item, version: p.version)
    }

    /// An item is another title than its server says.
    func match(_ t: ServerTitle, _ identity: ServerIdentity) async {
        await index.match(t.itemKeys, identity)
        await readItems()
    }
}
