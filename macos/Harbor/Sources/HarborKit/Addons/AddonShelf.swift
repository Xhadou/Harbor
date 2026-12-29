import Foundation

/// Where a profile's addons are kept, as Stremio describes them, in order (AddonManager.kt).
public protocol AddonShelf: Sendable {
    /// Tells one shelf from another.
    var id: String { get }
    var stremio: Bool { get }
    func read() async throws -> [JSON.Object]
    func write(before: [JSON.Object], next: [JSON.Object]) async throws
}

/// The Stremio account's own collection.
public struct StremioShelf: AddonShelf {
    private let key: String
    private let api: StremioAPI

    public init(key: String, api: StremioAPI = StremioAPI()) { self.key = key; self.api = api }

    public var id: String { key }
    public var stremio: Bool { true }
    public func read() async throws -> [JSON.Object] { try await api.addonCollection(key) }
    public func write(before: [JSON.Object], next: [JSON.Object]) async throws { try await api.addonCollectionSet(key, next) }
}

/// The addons were not sealed into the profile's vault (it is locked, or the service refused).
public struct NotSealed: Error, Sendable {}

/// The addons of a profile without a Stremio login: sealed in its Harbor account as addresses and
/// names. What each addon says of itself is asked of the addon, once while the app runs; one that
/// doesn't answer keeps its place in the list and is asked again the next time.
public struct HarborShelf: AddonShelf {
    private let vault: Vault
    private let syncId: String
    private let http: HTTPClient

    /// What addons said of themselves, by address, for the app's run.
    private static let described = Locked<[String: JSON.Object]>([:])

    public init(vault: Vault, syncId: String, http: HTTPClient = URLSessionHTTP()) {
        self.vault = vault; self.syncId = syncId; self.http = http
    }

    public var id: String { "harbor:\(syncId)" }
    public var stremio: Bool { false }

    public func read() async throws -> [JSON.Object] {
        let entries = await vault.addons(syncId)
        return await withTaskGroup(of: (Int, JSON.Object).self) { group in
            for (i, a) in entries.enumerated() {
                group.addTask {
                    if let known = Self.described.withLock({ $0[a.url] }) { return (i, known) }
                    return (i, await ask(a.url) ?? Self.bare(a))
                }
            }
            var out = [JSON.Object](repeating: JSON.Object(), count: entries.count)
            for await (i, a) in group { out[i] = a }
            return out
        }
    }

    public func write(before: [JSON.Object], next: [JSON.Object]) async throws {
        for a in next {
            if let url = AddonManager.urlOf(a), a["manifest"]?.object?["resources"] != nil { Self.described.withLock { $0[url] = a } }
        }
        if !(try await vault.recordAddons(syncId, before: Self.entries(before), after: Self.entries(next))) { throw NotSealed() }
    }

    private func ask(_ url: String) async -> JSON.Object? {
        guard let manifest = try? await http.getObject(url), let d = AddonManager.descriptor(url: url, manifest: manifest) else { return nil }
        Self.described.withLock { $0[url] = d }
        return d
    }

    private static func bare(_ a: AddonEntry) -> JSON.Object {
        ["transportUrl": .string(a.url), "manifest": ["id": .string(a.id), "name": .string(a.name)]]
    }

    static func entries(_ list: [JSON.Object]) -> [AddonEntry] {
        list.enumerated().compactMap { i, a in
            guard let url = AddonManager.urlOf(a), let id = AddonManager.idOf(a) else { return nil }
            return AddonEntry(url: url, id: id, name: AddonManager.nameOf(a), order: i)
        }
    }
}

/// Runs `attempt` after each wait in turn until it succeeds, and stops once the save is no longer
/// wanted (a newer one carries the newer position). A timed-out save on closing the player was
/// otherwise lost: nothing came after it. (AppModel.kt)
public func retrySave(
    waitsMs: [Int], stillWanted: () -> Bool, sleep: (Int) async throws -> Void = { try await Task.sleep(for: .milliseconds($0)) },
    attempt: () async -> Bool
) async -> Bool {
    for wait in waitsMs {
        if wait > 0 {
            do { try await sleep(wait) } catch { return false }
            if !stillWanted() { return false }
        }
        if await attempt() { return true }
    }
    return false
}

/// A write, then the list read again whether or not the write went through; each failure is told.
public func writeThenRefresh(_ write: () async throws -> Void, refresh: () async throws -> Void, onFailure: (Error) -> Void) async {
    do { try await write() } catch is CancellationError { return } catch { onFailure(error) }
    do { try await refresh() } catch is CancellationError { return } catch { onFailure(error) }
}
