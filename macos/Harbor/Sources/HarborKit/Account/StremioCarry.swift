import Foundation

/// What Harbor kept while a profile had no Stremio login goes into the account it has now
/// (signin-carry.ts, AppModel.kt `carryIntoStremio`): the watchlists of everyone on that login, and
/// the addons after its own. Nothing there is written over, and only what is there afterwards leaves
/// Harbor's lists, so a lost connection is made up for the next time.
///
/// Places have no such list: they go over once, after the sign-in, never over a newer one.
public actor StremioCarry {
    private let vault: Vault
    private let stremio: StremioAPI
    private let store: Store
    private let http: HTTPClient
    private let now: @Sendable () -> Int
    private var running = false

    public init(vault: Vault, stremio: StremioAPI = StremioAPI(), store: Store, http: HTTPClient = URLSessionHTTP(), now: @escaping @Sendable () -> Int = nowMs) {
        self.vault = vault; self.stremio = stremio; self.store = store; self.http = http; self.now = now
    }

    public struct Moved: Hashable, Sendable {
        public var titles = 0, addons = 0, places = 0
        public var any: Bool { titles + addons + places > 0 }
    }

    /// The profile has just signed in here: its places wait to go over.
    public func signedIn(_ syncId: String) { store.set(String(now()), for: Self.mark(syncId)) }
    private static func mark(_ syncId: String) -> String { "carry.places.\(syncId)" }

    /// One at a time: Home can load again while the first is still at it. `apart`: the profile's watching is its own record.
    @discardableResult
    public func run(holder: String, group: [String], key: String, apart: Bool, point: @Sendable (String) -> Double? = { _ in nil }) async -> Moved {
        var moved = Moved()
        // Signed out on another device meanwhile: the lists are what that profile goes on with.
        guard !running, await vault.stremioKey(holder) == key else { return moved }
        running = true
        defer { running = false }
        do {
            let addons = try await carryAddons(holder, key, &moved)
            // The holder first: a title it shares with another profile is then its own already.
            let order = [holder] + group.filter { $0 != holder }
            try await carryTitles(order, holder, key, addons, &moved)
        } catch { Log.carry.notice("not all carried into Stremio: \(String(describing: type(of: error)), privacy: .public)") }
        if !apart { await carryPlaces(holder, key, point, &moved) } else { store.remove(Self.mark(holder)) }
        return moved
    }

    /// The addresses the account has now.
    private func carryAddons(_ holder: String, _ key: String, _ moved: inout Moved) async throws -> [String] {
        let own = await vault.addons(holder)
        if own.isEmpty { return [] }
        let there = try await stremio.addonCollection(key)
        // Every Stremio account has some: none means the answer wasn't its list, and writing would replace it.
        if there.isEmpty { throw StremioRefused(message: "no addon list") }
        let missing = try await HarborShelf(vault: vault, syncId: holder, http: http).read().filter { a in
            !there.contains { AddonManager.urlOf($0) == AddonManager.urlOf(a) || AddonManager.idOf($0) == AddonManager.idOf(a) }
        }
        // One that didn't answer has nothing to tell Stremio yet: it waits for the next time.
        let ready = missing.filter { $0["manifest"]?.object?["resources"] != nil }
        let silent = Set(missing.filter { $0["manifest"]?.object?["resources"] == nil }.compactMap(AddonManager.urlOf))
        if !ready.isEmpty { try await stremio.addonCollectionSet(key, there + ready) }
        moved.addons = ready.count
        return own.map(\.url).filter { !silent.contains($0) }
    }

    private func carryTitles(_ order: [String], _ holder: String, _ key: String, _ addons: [String], _ moved: inout Moved) async throws {
        var kept: [String: [KeptTitle]] = [:]
        for id in order { kept[id] = await vault.titles(id) }
        if !addons.isEmpty { _ = try await vault.recordCarried(holder, titles: [], addons: addons) }
        guard kept.values.contains(where: { !$0.isEmpty }) else { return }
        var cloud = Set(try await stremio.library(key).filter { !$0.removed }.map(\.id))
        for id in order {
            var done: [String] = []
            var failure: Error?
            for title in kept[id] ?? [] {
                let m = title.item, had = title.forms.contains(where: cloud.contains), t = now()
                do {
                    // The records a shared login goes by, as TitleLibrary writes them.
                    if id != holder {
                        let owned = await vault.owners(holder)
                        if !had, !title.forms.contains(where: { owned[$0] != nil }) { _ = try await vault.recordOwnership(holder, ids: title.forms, on: false, t: t - 1) }
                        guard try await vault.recordOwnership(id, ids: title.forms, on: true, t: t) else { continue }
                    }
                    if !had { try await stremio.setInLibrary(key, id: m.id, type: m.type, name: m.name, poster: m.poster, on: true); moved.titles += 1 }
                } catch { failure = error; break }
                cloud.insert(m.id)
                done += title.forms
            }
            // What did go over is told even when the rest has to wait.
            if !done.isEmpty { _ = try await vault.recordCarried(id, titles: done, addons: []) }
            if let failure { throw failure }
        }
    }

    private func carryPlaces(_ id: String, _ key: String, _ point: @Sendable (String) -> Double?, _ moved: inout Moved) async {
        guard let at = store.string(Self.mark(id)).flatMap(Int.init) else { return }
        let own = await vault.privateContinue(id, point: point).filter { $0.id.hasPrefix("tt") && $0.mtimeMs <= at }.reversed()
        do {
            let there = own.isEmpty ? [:] : Dictionary(try await stremio.library(key).map { ($0.id, $0) }) { a, _ in a }
            for item in own {
                guard let s = item.state, there[item.id].flatMap(NewEpisodes.lastWatchedMs) ?? 0 <= item.mtimeMs else { continue }
                try await stremio.saveProgress(key, type: item.type, id: item.id, name: item.name, poster: item.poster, videoId: s.videoId ?? item.id,
                                               offsetMs: s.timeOffset, durationMs: s.duration, videos: nil, point: point(item.id))
                moved.places += 1
            }
            store.remove(Self.mark(id))
        } catch { Log.carry.notice("places wait to go into Stremio: \(String(describing: type(of: error)), privacy: .public)") }
    }
}
