import CryptoKit
import Foundation

/// The sources that turned out dead or a placeholder, on this Mac: what starts by itself passes them over until
/// their time is up (dead-streams.ts).
public struct DeadSources: Sendable {
    /// Failed before the first picture, or a placeholder in place of the film.
    public static let failed = 4 * 60 * 60 * 1000
    private static let usual = 7 * 24 * 60 * 60 * 1000
    static let key = "sources.dead"

    private let store: any Store
    private let now: @Sendable () -> Int

    public init(_ store: any Store, now: @escaping @Sendable () -> Int = nowMs) { self.store = store; self.now = now }

    /// A link can hold an addon's key, so only its digest is kept.
    static func name(_ s: AddonStream) -> String? {
        if let hash = s.infoHash, !hash.isEmpty { return "h:\(hash.lowercased()):\(s.fileIdx.map { String(Int($0)) } ?? "")" }
        if let url = s.url, !url.isEmpty { return "u:" + SHA256.hash(data: Data(url.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined() }
        if !s.addonId.isEmpty, let title = s.title, !title.isEmpty { return "t:\(s.addonId):\(title)" }
        return nil
    }

    private func read() -> JSON.Object {
        guard let text = store.string(Self.key), let all = (try? JSON(parsing: text))?.object else { return JSON.Object() }
        let now = now()
        var out = JSON.Object()
        for (k, v) in all {
            if let at = v["ts"]?.looseInt, now - at <= v["ttl"]?.looseInt ?? Self.usual { out[k] = v }
        }
        return out
    }

    public func mark(_ s: AddonStream, reason: String, for ttl: Int = failed) {
        guard let name = Self.name(s) else { return }
        var all = read()
        all[name] = .object(["ts": JSON(now()), "reason": .string(reason), "ttl": JSON(ttl)])
        store.set(JSON.object(all).serialized, for: Self.key)
    }

    /// Played after all.
    public func clear(_ s: AddonStream) {
        guard let name = Self.name(s) else { return }
        var all = read()
        guard all[name] != nil else { return }
        all[name] = nil
        store.set(JSON.object(all).serialized, for: Self.key)
    }

    /// Every one gets another chance.
    public func clearAll() { store.remove(Self.key) }
    public var count: Int { read().count }

    /// Those of now, read once for a whole list.
    public var list: List { List(names: Set(read().map(\.key))) }

    public struct List: Sendable {
        var names: Set<String> = []
        public init() {}
        init(names: Set<String>) { self.names = names }

        public func has(_ s: AddonStream) -> Bool {
            guard !names.isEmpty, let name = DeadSources.name(s) else { return false }
            return names.contains(name) || (s.infoHash.map { names.contains("h:\($0.lowercased()):") } ?? false)
        }
    }
}
