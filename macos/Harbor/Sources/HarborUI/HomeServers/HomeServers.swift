import AppKit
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
    /// What is known has been read from the disk.
    private(set) var ready = false

    @ObservationIgnored let store: ServerConnections
    @ObservationIgnored let way: ServerWay
    @ObservationIgnored let index: ServerIndex
    @ObservationIgnored private let sync: ServerSync
    @ObservationIgnored private var profile: String?
    @ObservationIgnored private var runner: Task<Void, Never>?
    @ObservationIgnored private var asked: Set<String> = []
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

    private func reload() { connections = profile.map(store.of) ?? [] }

    func readItems() async {
        let of = profile, list = await index.items(enabled.map(\.id))
        let grouped = await Task.detached(priority: .userInitiated) { ServerTitle.group(list) }.value
        guard of == profile else { return }
        items = list
        titles = grouped
        ready = true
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
        let why = await sync.run(c, step: { step in Task { @MainActor [weak self] in if self?.syncing[c.id] != nil { self?.syncing[c.id] = step } } })
        syncing[c.id] = nil
        guard profile == c.profile else { return }
        reload()
        health[c.id] = why == nil ? .active : .inactive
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
}
