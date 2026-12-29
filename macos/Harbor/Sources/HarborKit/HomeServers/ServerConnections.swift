import Foundation

/// One server a profile is connected to. The document keeps the current app's names, and fields
/// this build doesn't know stay in it.
public struct ServerConnection: Hashable, Sendable, Identifiable {
    public private(set) var document: JSON.Object

    public init(document: JSON.Object) {
        var d = document
        if d["refreshInterval"]?.string == nil { d["refreshInterval"] = "launch" }
        if d.int("refreshEveryValue") == nil, let days = d.int("refreshEveryDays") {
            d["refreshEveryValue"] = JSON(days)
            d["refreshEveryUnit"] = "days"
        }
        if d.string("preferredQuality") == nil {
            d["preferredQuality"] = .string((d.int("remoteBitrateKbps").flatMap { $0 > 0 ? ServerQuality.from(legacyKbps: $0) : nil } ?? .original).rawValue)
        }
        self.document = d
    }

    public init(id: String = UUID().uuidString.lowercased(), profile: String, provider: ServerProvider, name: String, origin: String, userId: String,
                priority: Int, now: Int = nowMs()) {
        document = [
            "id": .string(id), "profileId": .string(profile), "provider": .string(provider.rawValue), "name": .string(name), "origin": .string(origin),
            "userId": .string(userId), "enabled": true, "readProgress": true, "writeProgress": true, "fanOut": true, "includeContinueWatching": true,
            "directPlay": true, "transcodeFallback": true, "preferredQuality": "original", "priority": JSON(priority), "createdAt": JSON(now),
            "refreshInterval": "daily",
        ]
    }

    public enum Refresh: String, Sendable { case launch, daily, threeDays = "three-days", weekly, custom, manual }

    public enum Unit: String, Sendable, CaseIterable {
        case minutes, hours, days, weeks
        var ms: Int {
            switch self {
            case .minutes: 60_000
            case .hours: 3_600_000
            case .days: 86_400_000
            case .weeks: 604_800_000
            }
        }
    }

    public struct SyncResult: Hashable, Sendable {
        public var ok: Bool
        public var message: String
        public var at: Int
        public init(ok: Bool, message: String, at: Int) { self.ok = ok; self.message = message; self.at = at }
    }

    public var id: String { document.string("id") ?? "" }
    public var profile: String { document.string("profileId") ?? "" }
    public var provider: ServerProvider { document.string("provider").flatMap(ServerProvider.init) ?? .jellyfin }
    public var name: String { get { document.string("name") ?? provider.label } set { document["name"] = .string(newValue) } }
    public var origin: String { get { document.string("origin") ?? "" } set { document["origin"] = .string(newValue) } }
    public var userId: String { document.string("userId") ?? "" }
    public var enabled: Bool { get { document.bool("enabled") ?? true } set { document["enabled"] = .bool(newValue) } }
    public var priority: Int { document.int("priority") ?? 0 }
    public var directPlay: Bool { document.bool("directPlay") ?? true }
    public var transcodeFallback: Bool { document.bool("transcodeFallback") ?? true }
    public var readsProgress: Bool { document.bool("readProgress") ?? true }
    /// It is told of whatever is watched here, from any source.
    public var writesProgress: Bool { (document.bool("writeProgress") ?? true) && (document.bool("fanOut") ?? true) }

    public var quality: ServerQuality {
        get { document.string("preferredQuality").flatMap(ServerQuality.init) ?? .original }
        set { document["preferredQuality"] = .string(newValue.rawValue) }
    }

    /// Three days and weekly are what "Every…" is now.
    public var refresh: Refresh {
        get {
            let r = document.string("refreshInterval").flatMap(Refresh.init) ?? .launch
            return r == .threeDays || r == .weekly ? .custom : r
        }
        set {
            if newValue == .custom {
                let (n, unit) = every
                document["refreshEveryValue"] = JSON(n)
                document["refreshEveryUnit"] = .string(unit.rawValue)
            }
            document["refreshInterval"] = .string(newValue.rawValue)
        }
    }

    public var every: (Int, Unit) {
        get {
            switch document.string("refreshInterval") {
            case "three-days": (3, .days)
            case "weekly": (7, .days)
            default: (max(1, document.int("refreshEveryValue") ?? 1), document.string("refreshEveryUnit").flatMap(Unit.init) ?? .days)
            }
        }
        set {
            document["refreshInterval"] = "custom"
            document["refreshEveryValue"] = JSON(min(max(newValue.0, 1), 9999))
            document["refreshEveryUnit"] = .string(newValue.1.rawValue)
        }
    }

    public var lastSyncAt: Int? { get { document.int("lastSyncAt") } set { document["lastSyncAt"] = JSON(newValue) } }

    public var lastSync: SyncResult? {
        get {
            document.object("lastSyncResult").map { SyncResult(ok: $0.bool("ok") ?? false, message: $0.string("message") ?? "", at: $0.int("at") ?? 0) }
        }
        set { document["lastSyncResult"] = newValue.map { ["ok": .bool($0.ok), "message": .string($0.message), "at": JSON($0.at)] } }
    }

    /// The libraries it reads; nil takes them all.
    public var libraries: [String]? {
        get { document.strings("enabledLibraryIds") }
        set { document["enabledLibraryIds"] = newValue.map { .array($0.map(JSON.string)) } }
    }

    /// How long its list stays good; nil when time alone never makes it old.
    public var refreshMs: Int? {
        guard enabled else { return nil }
        switch refresh {
        case .manual, .launch: return nil
        case .custom, .threeDays, .weekly: return every.0 * every.1.ms
        case .daily: return Unit.days.ms
        }
    }

    public func syncDue(now: Int) -> Bool {
        if refresh == .launch { return enabled }
        guard let refreshMs else { return false }
        return lastSyncAt.map { now - $0 >= refreshMs } ?? true
    }

    /// The same server under the same sign-in, whatever else was changed.
    public func isSame(as o: ServerConnection) -> Bool {
        id == o.id && profile == o.profile && userId == o.userId && origin == o.origin && provider == o.provider
    }
}

/// Every profile's servers on this Mac; their tokens only ever in the Keychain.
public final class ServerConnections: Sendable {
    public static let key = "media-server.connections.v1"
    private let store: any Store
    private let secrets: any Store
    private let turn = Locked(())

    public init(store: any Store, secrets: any Store) { self.store = store; self.secrets = secrets }

    static func tokenKey(profile: String, id: String) -> String { "media-server.token.v1.\(profile).\(id)" }

    private var all: [ServerConnection] {
        (store.string(Self.key).flatMap { try? JSON(parsing: $0) }?.array ?? []).compactMap(\.object).map(ServerConnection.init(document:))
    }

    private func write(_ list: [ServerConnection]) { store.set(JSON.array(list.map { .object($0.document) }).serialized, for: Self.key) }

    /// In the order they were connected.
    public func of(_ profile: String) -> [ServerConnection] {
        all.enumerated().filter { $0.element.profile == profile }.sorted { ($0.element.priority, $0.offset) < ($1.element.priority, $1.offset) }.map(\.element)
    }

    public func find(_ id: String, profile: String) -> ServerConnection? { all.first { $0.id == id && $0.profile == profile } }
    /// Whoever it belongs to: the downloads are one list for all profiles.
    public func find(_ id: String) -> ServerConnection? { all.first { $0.id == id } }

    public func save(_ c: ServerConnection, token: String? = nil) {
        if let token { secrets.set(token, for: Self.tokenKey(profile: c.profile, id: c.id)) }
        turn.withLock { _ in
            var list = all
            if let i = list.firstIndex(where: { $0.id == c.id }) { list[i] = c } else { list.append(c) }
            write(list)
        }
    }

    /// Changes the stored one, so two changes at once don't undo each other. Nil when it is gone.
    @discardableResult
    public func update(_ id: String, profile: String, _ change: (inout ServerConnection) -> Void) -> ServerConnection? {
        turn.withLock { _ in
            var list = all
            guard let i = list.firstIndex(where: { $0.id == id && $0.profile == profile }) else { return nil }
            change(&list[i])
            write(list)
            return list[i]
        }
    }

    public func remove(_ id: String, profile: String) {
        secrets.remove(Self.tokenKey(profile: profile, id: id))
        turn.withLock { _ in write(all.filter { $0.id != id || $0.profile != profile }) }
    }

    /// A removed profile takes its servers along. The ids that went.
    public func removeAll(of profile: String) -> [String] {
        let gone = of(profile).map(\.id)
        for id in gone { remove(id, profile: profile) }
        secrets.remove(PlexSignIn.deviceKey(profile))
        return gone
    }

    func token(_ c: ServerConnection) -> String? { secrets.string(Self.tokenKey(profile: c.profile, id: c.id)) }
}
