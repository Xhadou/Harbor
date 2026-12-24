import Foundation

// The name and the picture friends see belong to the account and follow its primary profile
// (lib/account/name-sync.ts, name-sync-session.ts, avatar-sync.ts).

extension HarborAccount {
    func alias() async throws -> String? {
        guard let handle = username?.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_"))) else { return nil }
        let text = try await authed("\(api)/social/u/\(handle)")
        guard let o = (try? JSON(parsing: text))?.object else { throw unexpectedAnswer() }
        return o.content("alias")?.trimmed
    }

    public func setAlias(_ name: String) async throws { _ = try await authed("\(api)/social/me/profile", ["alias": .string(name)], method: "PATCH") }

    /// A PNG or a JPEG; nil takes the picture away.
    public func setPicture(_ picture: Data?) async throws {
        guard let picture else { _ = try await authed("\(api)/social/profile/avatar/remove", .object([:])); return }
        let edge = "harbor-\(UUID().uuidString)"
        var body = Data("--\(edge)\r\nContent-Disposition: form-data; name=\"avatar\"; filename=\"avatar\"\r\nContent-Type: \(picture.first == 0x89 ? "image/png" : "image/jpeg")\r\n\r\n".utf8)
        body.append(picture)
        body.append(Data("\r\n--\(edge)--\r\n".utf8))
        _ = try await authed("\(api)/social/profile/avatar", form: (type: "multipart/form-data; boundary=\(edge)", body: body))
    }
}

/// One account's name while it is signed in here. A newer edit wins over what was read; saves keep their order.
@MainActor
public final class NameSync {
    public enum Phase: Sendable { case idle, saving, saved, failed }

    private let load: () async throws -> String?
    private let save: (String) async throws -> Void
    private let apply: (String) -> Void
    private let tell: (Phase) -> Void
    private var name: String
    private var edited = false, ready = false, loading = false, saving = false, over = false
    private var confirmed: String?

    public init(name: String, load: @escaping () async throws -> String?, save: @escaping (String) async throws -> Void, apply: @escaping (String) -> Void, tell: @escaping (Phase) -> Void) {
        self.name = Self.cut(name); self.load = load; self.save = save; self.apply = apply; self.tell = tell
    }

    public convenience init(_ account: HarborAccount, name: String, apply: @escaping (String) -> Void, tell: @escaping (Phase) -> Void) {
        self.init(name: name, load: { try await account.alias() }, save: { try await account.setAlias($0) }, apply: apply, tell: tell)
    }

    private static func cut(_ s: String) -> String { String(s.trimmed.prefix(32)) }
    /// A name given for want of one is never sent.
    public static func usable(_ s: String) -> Bool { !s.isEmpty && s.wholeMatch(of: /Guest \d+/) == nil }

    public func start() async {
        guard !over, !loading, !ready else { return }
        loading = true
        defer { loading = false }
        tell(.saving)
        do {
            let theirs = try await load()
            if over { return }
            confirmed = theirs; ready = true
            if !edited, let theirs, Self.usable(theirs) { name = theirs; apply(theirs) }
            if Self.usable(name), name != confirmed { await flush() } else { tell(.idle) }
        } catch { if !over { tell(.failed) } }
    }

    public func update(_ next: String) async {
        let next = Self.cut(next)
        guard next != name else { return }
        name = next; edited = true
        await flush()
    }

    public func retry() async { if ready { await flush() } else { await start() } }
    public func stop() { over = true }

    private func flush() async {
        guard !over, ready, !saving, Self.usable(name), name != confirmed else { return }
        saving = true
        defer { saving = false }
        tell(.saving)
        do {
            while !over, Self.usable(name), name != confirmed {
                let asked = name
                try await save(asked)
                if over { return }
                confirmed = asked
            }
            if !over { tell(.saved) }
        } catch { if !over { tell(.failed) } }
    }
}

/// When Harbor asks who is watching (`profilePromptInterval`), kept on this Mac so it is known before a profile is.
public struct WhoPrompt: Sendable {
    private static let key = "whoPrompt"
    private let store: any Store
    public init(_ store: any Store) { self.store = store }
    private var doc: JSON.Object { store.string(Self.key).flatMap { try? JSON(parsing: $0) }?.object ?? [:] }
    private func write(_ o: JSON.Object) { store.set(JSON.object(o).serialized, for: Self.key) }

    /// Every launch, every so many minutes, or never.
    private var minutes: Int? { switch doc.string("interval") { case "15m": 15; case "30m": 30; default: nil } }
    public func keep(interval: String) { var o = doc; o["interval"] = .string(interval); write(o) }
    public func chose(_ syncId: String, now: Int = nowMs()) { var o = doc; o["last"] = .string(syncId); o["at"] = JSON(now); write(o) }

    /// The profile that was on last, also before this launch.
    public func last(_ profiles: [Profile]) -> Profile? { profiles.first { $0.syncId == doc.string("last") } }

    /// The profile a launch goes straight to; nil asks. `locked`: one with a PIN always asks.
    public func straightTo(_ profiles: [Profile], locked: (Profile) -> Bool, now: Int = nowMs()) -> Profile? {
        let only = profiles.count == 1 ? profiles[0] : nil
        guard let p = only ?? last(profiles), !locked(p) else { return nil }
        if only != nil || doc.string("interval") == "never" { return p }
        return minutes.map { now - (doc.int("at") ?? 0) < $0 * 60_000 } == true ? p : nil
    }

    /// Coming back to the window after the time is up.
    public func due(_ profiles: [Profile], now: Int = nowMs()) -> Bool {
        guard profiles.count > 1, let minutes else { return false }
        return now - (doc.int("at") ?? 0) >= minutes * 60_000
    }
}
