import Foundation

/// A device signed in to the Harbor account, as Settings lists it (sessions.ts `SessionView`).
public struct SessionInfo: Hashable, Sendable, Identifiable {
    public let id, name, app, os: String
    public let lastSeen: Int
    public let current: Bool
    /// This Mac may sign it out: it was on the account before that one arrived.
    public let endable: Bool

    public init(id: String, name: String, app: String, os: String, lastSeen: Int, current: Bool, endable: Bool) {
        (self.id, self.name, self.app, self.os) = (id, name, app, os)
        (self.lastSeen, self.current, self.endable) = (lastSeen, current, endable)
    }

    /// The picture for the kind of device it is.
    public var symbol: String {
        if os.hasPrefix("Android") { return name == "Android TV" ? "tv" : "smartphone" }
        return os.hasPrefix("macOS") ? "laptopcomputer" : "desktopcomputer"
    }

    /// When it was last used: the time within a day, the weekday within a week, a date after that.
    public func seen(now: Date, language: String, zone: TimeZone = .current) -> String {
        let at = Date(timeIntervalSince1970: Double(lastSeen) / 1000), age = now.timeIntervalSince(at)
        var style = Date.FormatStyle(locale: Locale(identifier: language), timeZone: zone)
        if age < 86_400 { style = style.hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits) }
        else if age < 7 * 86_400 { style = style.weekday(.abbreviated) }
        else { style = style.day(.twoDigits).month(.twoDigits).year(.twoDigits) }
        return at.formatted(style)
    }
}

public struct SessionList: Hashable, Sendable {
    public var sessions: [SessionInfo] = []
    public var autoEndDays = 180
    public static let choices = [7, 30, 90, 180, 365]
    public init() {}
}

extension Sessions {
    private static let skewMs = 5 * 60_000

    /// Every device on the account, this one first, from a fresh read of `state`.
    public func list(_ state: [JSON]) -> SessionList {
        guard let account = harbor.accountId else { return SessionList() }
        let value = state.first { $0["key"]?.text == Self.key }?["value"]
        let order = observe(account, Self.sessionsOf(value))
        let own = readOwn(account)?.id
        var out = SessionList()
        if let days = value?["autoEndDays"]?.looseInt, SessionList.choices.contains(days) { out.autoEndDays = days }
        let limit = out.autoEndDays * Self.dayMs
        let now = now()
        for (id, e) in Self.sessionsOf(value) {
            guard let s = e.object, let seen = Self.num(s, "lastSeen") else { continue }
            if let by = Self.str(s, "endedBy"), let at = Self.num(s, "endedAt"), at <= now + Self.skewMs {
                let counts = Self.str(s, "endReason") == "inactive" ? at - seen > limit : by == id || isOlder(order, by, id)
                if counts { continue }
            }
            out.sessions.append(SessionInfo(
                id: id, name: Self.str(s, "name") ?? "", app: Self.str(s, "app") ?? "", os: Self.str(s, "os") ?? "",
                lastSeen: seen, current: id == own, endable: own != nil && id != own && isOlder(order, own, id)))
        }
        out.sessions.sort { ($0.current ? 1 : 0, $0.lastSeen) > ($1.current ? 1 : 0, $1.lastSeen) }
        return out
    }

    /// This Mac's own name in the list; blank goes back to "Mac".
    public func rename(_ name: String) async throws {
        guard let account = harbor.accountId, let own = readOwn(account)?.id else { return }
        let now = now()
        let clean = name.trimmed.take(60).nilIfBlank ?? device.name
        try await edit { sessions, _ in
            guard let mine = sessions[own]?.object else { return }
            sessions[own] = .object(mine.setting([("name", .string(clean)), ("lastSeen", JSON(now)), ("updatedAt", JSON(now))]))
        }
    }

    /// Signs out devices that arrived after this one; any other id is left alone.
    public func end(_ ids: Set<String>) async throws {
        guard let account = harbor.accountId, let own = readOwn(account)?.id else { return }
        let order = readOrder(account), now = now()
        try await edit { sessions, _ in
            for id in ids where self.isOlder(order, own, id) {
                guard let target = sessions[id]?.object, Self.str(target, "endedBy") == nil else { continue }
                sessions[id] = .object(target.setting([
                    ("endedBy", .string(own)), ("endedAt", JSON(now)), ("endReason", "signed-out"), ("updatedAt", JSON(now)),
                ]))
            }
        }
    }

    public func setAutoEnd(days: Int) async throws {
        guard SessionList.choices.contains(days) else { return }
        let now = now()
        try await edit { _, doc in
            doc["autoEndDays"] = JSON(days)
            doc["autoEndUpdatedAt"] = JSON(now)
        }
    }

    /// Reads, changes and writes the list, again when another device wrote first.
    private func edit(_ change: (inout JSON.Object, inout JSON.Object) -> Void) async throws {
        var current = try await sync.state().first { $0["key"]?.text == Self.key }?.object
        for _ in 0..<4 {
            var doc = current?["value"]?.object ?? JSON.Object()
            var sessions = Self.sessionsOf(current?["value"])
            change(&sessions, &doc)
            doc["sessions"] = .object(sessions)
            guard let answer = try await sync.push(Self.key, baseRev: current.flatMap { Self.num($0, "rev") } ?? 0, value: .object(doc)) else { return }
            current = answer
        }
        throw keptRefusing()
    }
}
