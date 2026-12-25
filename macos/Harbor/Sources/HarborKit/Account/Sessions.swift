import Foundation

/// How this Mac appears in the account's device list (sessions.ts `describeDevice`).
public struct DeviceDescription: Sendable {
    public var name: String
    public var app: String
    public var os: String

    public init(name: String, app: String, os: String) { self.name = name; self.app = app; self.os = os }

    /// As the Mac app names itself: "Mac", "Harbor <version>", "macOS <version>".
    public static func mac(appVersion: String, osVersion: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> DeviceDescription {
        let v = osVersion.patchVersion > 0
            ? "\(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion)"
            : "\(osVersion.majorVersion).\(osVersion.minorVersion)"
        return DeviceDescription(name: "Mac", app: "Harbor \(appVersion)", os: "macOS \(v)")
    }
}

/// This Mac in the account's `devices` document, the list Settings › Harbor account shows
/// (sessions.ts, Sessions.kt; same rules): a heartbeat every ten minutes; a sign-out written by
/// another session counts only when that session was on the account before this one (the order
/// this Mac first saw sessions in what the server sent), an inactivity end only when this Mac
/// really was idle that long; anything else is refused and marked so.
public actor Sessions {
    private let store: Store
    let harbor: HarborAccount
    let sync: SyncDocs
    let device: DeviceDescription
    let now: @Sendable () -> Int

    static let key = "account:devices"
    private static let heartbeatMs = 10 * 60_000
    static let dayMs = 24 * 3_600_000
    static let autoEndDays = 180

    public init(store: Store, harbor: HarborAccount, device: DeviceDescription, sync: SyncDocs? = nil, now: @escaping @Sendable () -> Int = nowMs) {
        self.store = store
        self.harbor = harbor
        self.sync = sync ?? harbor
        self.device = device
        self.now = now
    }

    static func ownKey(_ account: String) -> String { "session.\(account)" }
    static func orderKey(_ account: String) -> String { "sessionOrder.\(account)" }

    /// The account was deleted: nothing of its sessions stays on this Mac.
    public func forget(_ account: String) { for k in [Self.ownKey(account), Self.orderKey(account)] { store.remove(k) } }

    struct Own {
        let id: String
        let signedInAt: Int
        let lastActive: Int
    }

    func readOwn(_ account: String) -> Own? {
        guard let o = store.string(Self.ownKey(account)).flatMap({ try? JSON(parsing: $0) })?.object,
              let id = Self.str(o, "id"), let at = Self.num(o, "signedInAt") else { return nil }
        return Own(id: id, signedInAt: at, lastActive: Self.num(o, "lastActive") ?? 0)
    }

    private func writeOwn(_ account: String, _ own: Own?) {
        guard let own else {
            store.remove(Self.ownKey(account))
            store.remove(Self.orderKey(account))
            return
        }
        store.set(JSON.object(["id": .string(own.id), "signedInAt": JSON(own.signedInAt), "lastActive": JSON(own.lastActive)]).serialized, for: Self.ownKey(account))
    }

    /// Session id → the place it first appeared in; sessions seen in the same pull share one.
    func readOrder(_ account: String) -> [String: Int] {
        var out: [String: Int] = [:]
        for (k, v) in store.string(Self.orderKey(account)).flatMap({ try? JSON(parsing: $0) })?.object ?? JSON.Object() { out[k] = v.looseInt ?? 0 }
        return out
    }

    @discardableResult
    func observe(_ account: String, _ sessions: JSON.Object) -> [String: Int] {
        var order = readOrder(account)
        let fresh = sessions.keys.filter { order[$0] == nil }
        if !fresh.isEmpty {
            let next = (order.values.max() ?? -1) + 1
            for id in fresh { order[id] = next }
            var o = JSON.Object()
            for (k, v) in order.sorted(by: { $0.key < $1.key }) { o[k] = JSON(v) }
            store.set(JSON.object(o).serialized, for: Self.orderKey(account))
        }
        return order
    }

    func isOlder(_ order: [String: Int], _ older: String?, _ newer: String) -> Bool {
        guard let older, let a = order[older], let b = order[newer] else { return false }
        return a < b
    }

    static func sessionsOf(_ value: JSON?) -> JSON.Object {
        var out = JSON.Object()
        for (k, v) in value?["sessions"]?.object ?? JSON.Object() where v.object != nil { out[k] = v }
        return out
    }

    /// After every pull. True when another session signed this Mac out: the caller signs out of
    /// Harbor and forgets the vault key.
    public func settle(_ state: [JSON]) async throws -> Bool {
        guard let account = harbor.accountId else { return false }
        let now = now()
        let prior = readOwn(account)
        let own = Own(id: prior?.id ?? UUID().uuidString.lowercased(), signedInAt: prior?.signedInAt ?? now, lastActive: now)
        writeOwn(account, own)
        var current = state.first { $0["key"]?.text == Self.key }?.object
        observe(account, Self.sessionsOf(current?["value"]))
        for _ in 0..<4 {
            let rev = current.flatMap { Self.num($0, "rev") } ?? 0
            let value = current?["value"]?.object
            var sessions = Self.sessionsOf(current?["value"])
            let order = readOrder(account)
            let mine = sessions[own.id]?.object
            let limit = (value.flatMap { Self.num($0, "autoEndDays") } ?? Self.autoEndDays) * Self.dayMs
            let next: JSON.Object
            if let mine, Self.str(mine, "endedBy") != nil {
                let idle = now - (prior?.lastActive ?? own.signedInAt) > limit
                let allowed = Self.str(mine, "endReason") == "inactive" ? idle : isOlder(order, Self.str(mine, "endedBy"), own.id)
                if allowed {
                    writeOwn(account, nil)
                    return true
                }
                next = entry(own, mine, refused: now)
            } else {
                let fresh = mine.map { m in
                    Self.str(m, "app") == device.app && Self.str(m, "os") == device.os && now - (Self.num(m, "lastSeen") ?? 0) < Self.heartbeatMs
                } ?? false
                if fresh { return false }
                next = entry(own, mine, refused: nil)
            }
            sessions[own.id] = .object(next)
            let doc = (value ?? JSON.Object()).setting([("sessions", .object(sessions))])
            guard let answer = try await sync.push(Self.key, baseRev: rev, value: .object(doc)) else { return false }
            current = answer
            observe(account, Self.sessionsOf(answer["value"]))
        }
        return false
    }

    /// At a sign-out here: the other devices drop this Mac from their lists. One try.
    public func announceSignOut() async {
        guard let account = harbor.accountId, let own = readOwn(account) else { return }
        writeOwn(account, nil)
        guard let current = try? await sync.state().first(where: { $0["key"]?.text == Self.key })?.object,
              let value = current["value"]?.object else { return }
        var sessions = Self.sessionsOf(.object(value))
        guard let mine = sessions[own.id]?.object else { return }
        let now = now()
        sessions[own.id] = .object(mine.setting([
            ("endedBy", .string(own.id)), ("endedAt", JSON(now)), ("endReason", "signed-out"), ("updatedAt", JSON(now)),
        ]))
        _ = try? await sync.push(Self.key, baseRev: Self.num(current, "rev") ?? 0, value: .object(value.setting([("sessions", .object(sessions))])))
    }

    private func entry(_ own: Own, _ previous: JSON.Object?, refused: Int?) -> JSON.Object {
        let now = now()
        let r = refused ?? previous.flatMap { Self.num($0, "endRefusedAt") }
        return [
            "id": .string(own.id),
            // A name given on another device (Rename on the Mac lists only its own) is kept.
            "name": .string(previous.flatMap { Self.str($0, "name")?.nilIfBlank } ?? device.name),
            "app": .string(device.app), "os": .string(device.os),
            "signedInAt": JSON(own.signedInAt), "lastSeen": JSON(now), "updatedAt": JSON(now),
            "endedBy": nil, "endedAt": nil, "endReason": nil,
            "endRefusedAt": r.map { JSON($0) } ?? .null,
        ]
    }

    /// `(this[k] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull`
    static func str(_ o: JSON.Object, _ k: String) -> String? { o[k]?.text }
    /// The same, `longOrNull`.
    static func num(_ o: JSON.Object, _ k: String) -> Int? { o[k]?.looseInt }
}
