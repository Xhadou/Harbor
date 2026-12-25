import Foundation
import Security

/// The one sign-in both editions of Harbor for the Mac use. Renewing it replaces its secret, so whichever edition runs
/// leaves the other what it has now, or that one would come back with a dead one.
///
/// The React edition keeps all its secrets in one Keychain item, a JSON object of texts (secret-store.ts,
/// secret_vault.rs). Of these only the session, the two keys of its account and word of deleted accounts are touched here.
/// An item that can't be read is never written, and where there is none, none is made.
public struct SharedSession: Sendable {
    static let account = "secrets", field = "harbor.theme-session.shared"
    static func vaultKey(_ id: String) -> String { "harbor.vault-key.v2.\(id)" }
    static func passwordKey(_ id: String) -> String { "harbor.vault-password.v1.\(id)" }
    /// This Mac in the account's list of devices (`Sessions`, sessions.ts): one, whichever edition is open.
    static func deviceKey(_ id: String) -> String { "harbor.device-session.v1.\(id)" }

    /// When this edition's session was last renewed, as the React edition's `refreshedAt`.
    static let refreshedAt = "harborRefreshedAt"
    /// The account whose session was last left in the item.
    static let left = "harborLeft"

    /// The accounts deleted in one edition, for the other to clear what it holds of them at its next start
    /// (device-owner.ts). This edition's is there once it has been here: without it nobody would ever take the word away.
    static let forThem = "harbor.account.erased.react", forUs = "harbor.account.erased.swift"
    /// Deleted here, and not in the item yet.
    static let erasedHere = "harborErased"

    private let service: String
    private let store: any Store
    private let secrets: any Store
    private let items: any KeychainItems
    private let takes: @Sendable (String) -> Bool
    private let now: @Sendable () -> Int
    /// The item is read, changed and written as a whole.
    private static let turn = Locked(())

    /// `takes`: whether the React edition's things are this account's, or nobody's yet. Only its own storage says so.
    init(service: String, store: any Store, secrets: any Store, items: any KeychainItems, now: @escaping @Sendable () -> Int = nowMs,
         takes: @escaping @Sendable (String) -> Bool) {
        self.service = service; self.store = store; self.secrets = secrets; self.items = items; self.now = now; self.takes = takes
    }

    /// Nil for every build but the one that takes the React edition's place, and on a phone.
    public init?(bundleId: String, environment: [String: String], store: any Store, secrets: any Store) {
        #if os(macOS)
        guard FirstRun.source(bundleId: bundleId, environment: environment) == bundleId else { return nil }
        self.init(service: bundleId, store: store, secrets: secrets, items: SystemKeychain()) { OldApp.takes($0, bundleId: bundleId) }
        #else
        return nil
        #endif
    }

    // MARK: At the start

    /// Before anything uses the session: what the React edition did with it since. A newer one is taken; one of another
    /// account waits for this Mac to change hands, as every such sign-in does. Signed out there is signed out here.
    public func take() {
        Self.turn.withLock { _ in
            guard var item = read() else { return }
            let owner = DeviceOwner(store: store, secrets: secrets)
            clearDeleted(&item, owner)
            let id = store.string("harborUserId")
            guard let theirs = Theirs(item) else {
                // Without its key too it was signed out of. A session the service refused leaves the key where it is.
                if let id, store.string(Self.left) == id, item[Self.vaultKey(id)] == nil { leave(id, owner) }
                return
            }
            let mine = secrets.string("harborToken")
            if mine == theirs.token, secrets.string("harborRefresh") == theirs.refresh { store.set(String(theirs.at), for: Self.refreshedAt) }
            else if theirs.at > (at ?? (mine == nil ? -1 : 0)) {
                keys(of: theirs.id, from: item, over: true)
                store.set(String(theirs.at), for: Self.refreshedAt)
                let session = SignedSession(token: theirs.token, refresh: theirs.refresh, id: theirs.id, username: theirs.username)
                if owner.belongsToAnother(theirs.id) { return owner.hold(session) }
                owner.claim(theirs.id)
                HarborAccount.take(session, store, secrets)
            }
            if store.string("harborUserId") == theirs.id {
                keys(of: theirs.id, from: item, over: false)
                if let both = Self.device(item[Self.deviceKey(theirs.id)]?.string), both.string("id") != device(of: theirs.id)?.string("id") {
                    store.set(JSON.object(both.setting([("lastActive", JSON(now()))])).serialized, for: Sessions.ownKey(theirs.id))
                }
            }
        }
    }

    /// Deleted in the React edition: what it kept here goes by the road of a deletion made here.
    private func clearDeleted(_ item: inout JSON.Object, _ owner: DeviceOwner) {
        let gone = Self.ids(item[Self.forUs]?.string)
        guard !gone.isEmpty else { return }
        owner.settle(store.string("harborUserId"))
        for id in gone {
            if store.string("harborUserId") == id {
                HarborAccount.forgetSession(store, secrets)
                Vault.forget(store, secrets)
                store.set("false", for: HarborAccount.knownKey)
                store.remove(Self.left)
            }
            owner.eraseLeft(id)
        }
        item[Self.forUs] = "[]"
        _ = save(item)
    }

    /// The account was deleted here.
    public func erased(_ account: String) {
        store.set(Self.list(Self.ids(store.string(Self.erasedHere)) + [account]), for: Self.erasedHere)
        write()
    }

    private func passOnDeleted() {
        let gone = Self.ids(store.string(Self.erasedHere))
        guard !gone.isEmpty else { return }
        if var item = read() {
            let known = Self.ids(item[Self.forThem]?.string)
            item[Self.forThem] = .string(Self.list(known + gone.filter { !known.contains($0) }))
            guard save(item) else { return }
        } else if items.read(service, Self.account).status != errSecItemNotFound { return }
        store.remove(Self.erasedHere)
    }

    static func ids(_ text: String?) -> [String] { text.flatMap { try? JSON(parsing: $0) }?.array?.compactMap(\.string) ?? [] }
    private static func list(_ ids: [String]) -> String { JSON.array(ids.map(JSON.string)).serialized }

    private func leave(_ id: String, _ owner: DeviceOwner) {
        owner.settle(id)
        store.set("true", for: HarborAccount.knownKey)
        HarborAccount.forgetSession(store, secrets)
        Vault.forget(store, secrets)
        // Ended there: the next sign-in is another device in the account's list.
        for k in [Sessions.ownKey(id), Sessions.orderKey(id), Self.left] { store.remove(k) }
    }

    private func device(of id: String) -> JSON.Object? { Self.device(store.string(Sessions.ownKey(id))) }

    private static func device(_ text: String?) -> JSON.Object? {
        guard let o = text.flatMap({ try? JSON(parsing: $0) })?.object, let id = o["id"]?.string, let at = o["signedInAt"]?.looseInt else { return nil }
        return ["id": .string(id), "signedInAt": JSON(at)]
    }

    private func keys(of id: String, from item: JSON.Object, over: Bool) {
        for (own, name) in Self.names(id) { if let v = item[name]?.string, over || secrets.string(own) == nil { secrets.set(v, for: own) } }
    }

    private static func names(_ id: String) -> [(own: String, theirs: String)] {
        [(Vault.keyName(id), vaultKey(id)), (Vault.passwordKeyName(id), passwordKey(id))]
    }

    // MARK: After every change

    /// Brings the item in line with what is kept here. Can be done at any time, and again: what a crash or a refusal kept
    /// from getting there does at the next one, the next start at the latest. Off the main thread.
    public func write() {
        Self.turn.withLock { _ in
            passOnDeleted()
            guard var item = read() else { return }
            let before = item, theirs = Theirs(item)
            guard let id = store.string("harborUserId") else {
                // Whose things are here says whose session it was.
                guard let theirs, theirs.id == DeviceOwner(store: store, secrets: secrets).current else { return }
                store.remove(Self.left)
                item[Self.field] = nil
                item[Self.deviceKey(theirs.id)] = nil
                return _ = save(item)
            }
            // Couldn't be read just now.
            guard let token = secrets.string("harborToken") else { return }
            let refresh = secrets.string("harborRefresh")
            if let theirs, theirs.id != id {
                // Its things are that account's, which its own sign-in puts out of the way.
                store.remove(Self.left)
                item[Self.field] = nil
                return _ = save(item)
            }
            guard theirs != nil || takes(id) else { return }
            if theirs?.token != token || theirs?.refresh != refresh {
                let at = max(now(), (at ?? 0) + 1, (theirs?.at ?? 0) + 1)
                store.set(String(at), for: Self.refreshedAt)
                var session = theirs?.whole ?? JSON.Object(), user = session.object("user") ?? JSON.Object()
                user["id"] = .string(id)
                user["username"] = .string(store.string("harborUser") ?? theirs?.username ?? "")
                session["token"] = .string(token)
                session["refresh"] = JSON(refresh)
                session["user"] = .object(user)
                session["refreshedAt"] = JSON(at)
                item[Self.field] = .string(JSON.object(session).serialized)
            }
            for (own, name) in Self.names(id) { if let v = secrets.string(own) { item[name] = .string(v) } }
            if let mine = device(of: id), mine != Self.device(item[Self.deviceKey(id)]?.string) {
                item[Self.deviceKey(id)] = .string(JSON.object(mine).serialized)
            }
            if item[Self.forUs] == nil { item[Self.forUs] = "[]" }
            if item != before {
                store.remove(Self.left)
                guard save(item) else { return }
            }
            store.set(id, for: Self.left)
        }
    }

    /// A sign-out forgot these accounts' keys; so does the React edition at one of its own.
    func forgetKeys(of accounts: Set<String>) {
        Self.turn.withLock { _ in
            guard var item = read() else { return }
            let before = item
            for id in accounts { for (_, name) in Self.names(id) { item[name] = nil } }
            if item != before { _ = save(item) }
        }
    }

    // MARK: The item

    private var at: Int? { store.string(Self.refreshedAt).flatMap { Int($0) } }

    /// The session as the React edition reads it (theme-auth.ts `parseSession`).
    private struct Theirs {
        let whole: JSON.Object
        let token: String, refresh: String?, id: String, username: String, at: Int

        init?(_ item: JSON.Object) {
            guard let o = item[SharedSession.field]?.string.flatMap({ try? JSON(parsing: $0) })?.object, let token = o["token"]?.string,
                  let user = o.object("user"), let id = user["id"]?.string, let username = user["username"]?.string else { return nil }
            whole = o; self.token = token; refresh = o["refresh"]?.string; self.id = id; self.username = username
            at = o["refreshedAt"]?.double.flatMap { Int(exactly: $0.rounded()) } ?? 0
        }
    }

    /// Nil where there is none, or none that can be read.
    private func read() -> JSON.Object? {
        let (status, data) = items.read(service, Self.account)
        if status == errSecItemNotFound { return nil }
        // Half a character JavaScript may keep in a text can't be kept here: such an item is left alone too.
        let mark = Data("\u{FFFD}".utf8)
        guard status == errSecSuccess, let data, let whole = try? JSON(parsing: data), let item = whole.object,
              data.range(of: mark) != nil || whole.data.range(of: mark) == nil else {
            Log.account.error("the React edition's sign-ins can't be read (\(status)); left as they are")
            return nil
        }
        return item
    }

    private func save(_ item: JSON.Object) -> Bool {
        let status = items.write(service, Self.account, JSON.object(item).data)
        if status != errSecSuccess { Log.account.error("the session could not be left for the React edition (\(status))") }
        return status == errSecSuccess
    }
}
