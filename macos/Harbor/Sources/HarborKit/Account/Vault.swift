import Foundation

public enum VaultStatus: Sendable {
    /// Nobody on the account has set the vault up.
    case off
    /// The account has a key and this Mac does not (or holds an older one).
    case locked
    case ready
}

/// A profile's own watched marks (manual-watched.ts keys "id|season|episode"; film ids).
public struct WatchedMarks: Hashable, Sendable {
    public var episodes: Set<String>
    public var unwatched: Set<String>
    public var movies: Set<String>
    /// When each "unwatched" was said: what Stremio was told later wins.
    public var unwatchedAt: [String: Int]

    public init(episodes: Set<String> = [], unwatched: Set<String> = [], movies: Set<String> = [], unwatchedAt: [String: Int] = [:]) {
        self.episodes = episodes; self.unwatched = unwatched; self.movies = movies; self.unwatchedAt = unwatchedAt
    }
}

/// A title's library record for one profile (profile-library.ts): the later record decides.
public struct OwnerRecord: Hashable, Sendable {
    public var on: Bool
    public var t: Int
}

/// A sign-in or a choice as the vault carries it: when it last changed, and the Mac's stored value
/// (nil: disconnected).
public struct SigninEntry: Hashable, Sendable {
    public var t: Int
    public var v: String?
    /// Taken out here because its token was refused, not signed out of by anybody. Said on this device alone.
    var lost = false
    /// Whose it was, while it is lost.
    var name: String?

    public init(t: Int, v: String?) { self.t = t; self.v = v }
}

/// The account vault on this Mac (Vault.kt): the key (from a device that has it, the password,
/// or the recovery key) and what each profile sealed with it: its Stremio sign-in, sign-ins to
/// other services, keys, PIN, which titles it put in a shared library, its private Continue
/// Watching and watched marks.
///
/// The documents are kept as the server sent them, still sealed, and opened when read. The vault
/// key and the key the password unlocks it with sit in `secrets` (the keychain).
public actor Vault {
    let store: Store
    let secrets: Store
    let harbor: HarborAccount
    let sync: SyncDocs
    let now: @Sendable () -> Int
    private(set) var docs: JSON.Object
    /// What a document held at a revision: always both from the same answer.
    private struct Known { let value: JSON, rev: Int }
    /// Each document as the account last said it is, or took it from here: a change starts from there and is sent at once.
    /// In memory only, so that a revision never outlives a run.
    private var known: [String: Known] = [:]
    private var pending: VaultCrypto.PendingLink?
    /// What is on its way to the account, by profile (Watching/VaultEdits.swift).
    var held: [String: [VaultEdit]] = [:]
    var heldFor: String?
    var sending: Set<String> = []
    /// Counts what is asked of the account and written to it, in order: the last answer taken in, and what was written by when.
    private var turn = 0, taken = 0
    private var written: [String: (at: Int, over: Int)] = [:]
    /// How many entries of a document stayed behind because it was too large (status.ts notSyncing).
    public internal(set) var leftBehind: [String: Int] = [:]
    /// When something last reached the account from here (status.ts lastPushAt).
    public internal(set) var sentAt: Int?

    private static let docsKey = "vaultDocs"
    static let keys = "account:vaultkeys"
    private static let link = "account:vaultlink"
    private static let linkTtlMs = 15 * 60_000
    private static let sections = ["vault", "sealed.library", "sealed.watching", "sealed.watched", "sealed.watchedby", "settings", "home", "anime", "services"]
    /// How long a shown code stays good; a new one is asked for a little before.
    public static let codeLifetimeMs = linkTtlMs - 60_000

    /// `sync` is where the sealed documents and the link document are read and written: the account itself unless a test hands in its own.
    public init(store: Store, secrets: Store, harbor: HarborAccount, sync: SyncDocs? = nil, now: @escaping @Sendable () -> Int = nowMs) {
        self.store = store
        self.secrets = secrets
        self.harbor = harbor
        self.sync = sync ?? harbor
        self.now = now
        docs = store.string(Self.docsKey).flatMap { try? JSON(parsing: $0) }?.object ?? JSON.Object()
    }

    func saveDocs() { store.set(JSON.object(docs).serialized, for: Self.docsKey) }

    static func keyOf(_ d: JSON) -> String? { d["key"]?.text }

    /// Before the account is asked: `ingest` then knows what was written here while the answer was on its way.
    public func asks() -> Int { turn += 1; return turn }

    /// A document as the account took it from here, in place of revision `rev`.
    func wrote(_ key: String, _ doc: JSON, over rev: Int) {
        docs[key] = doc
        // Which revision a new document got, only the service knows.
        known[key] = rev > 0 ? Known(value: doc, rev: rev + 1) : nil
        written[key] = (asks(), rev)
        saveDocs()
    }

    /// Keeps the documents the vault needs from a fresh pull; everything else is ignored. `asked`: from before the pull. One
    /// written here since stays where the answer doesn't know of it yet, and an answer older than the last is let go.
    public func ingest(_ state: [JSON], asked: Int? = nil) {
        let asked = asked ?? asks()
        guard asked > taken else { return }
        taken = asked
        written = written.filter { $0.value.at > asked }
        var kept = JSON.Object(), at: [String: Known] = [:]
        for (key, w) in written where (state.first { Self.keyOf($0) == key }?["rev"]?.looseInt ?? 0) <= w.over { kept[key] = docs[key]; at[key] = known[key] }
        for d in state {
            guard let key = Self.keyOf(d), let value = d["value"], kept[key] == nil else { continue }
            if key == Self.keys || Self.sections.contains(where: { key.hasSuffix(":\($0)") }) {
                kept[key] = value
                if let rev = d["rev"]?.looseInt, rev > 0 { at[key] = Known(value: value, rev: rev) }
            }
        }
        docs = kept
        known = at
        saveDocs()
        unlockWithPassword()
    }

    static func keyName(_ account: String) -> String { "vaultKey.\(account)" }
    private func keyName(_ account: String) -> String { Self.keyName(account) }
    static func passwordKeyName(_ account: String) -> String { "passwordKey.\(account)" }
    func passwordKeyName(_ account: String) -> String { Self.passwordKeyName(account) }

    /// From sign-in: what the password unlocks the vault key with, used after the next pull.
    public func rememberPasswordKey(_ wrapKey: Data) {
        guard let account = harbor.accountId else { return }
        secrets.set(wrapKey.base64EncodedString(), for: passwordKeyName(account))
        harbor.shared?.write()
    }

    /// What the password of the account that is on unlocks the vault with.
    public var passwordKey: Data? { harbor.accountId.flatMap(passwordKey) }

    private func passwordKey(_ account: String) -> Data? { secrets.string(passwordKeyName(account)).flatMap { Data(base64Encoded: $0) } }

    private func unlockWithPassword() {
        guard status() == .locked, let account = harbor.accountId, let raw = openedWithPassword(account) else { return }
        storeKey(raw)
    }

    /// The account's key out of the copy its password locks; nil when that isn't the password known here.
    private func openedWithPassword(_ account: String) -> Data? {
        guard let wrapKey = passwordKey(account), let wrap = docs[Self.keys]?.object?["password"]?.object else { return nil }
        func f(_ k: String) -> String? { wrap[k]?.text }
        // Only the key the account uses now: a wrap left from an earlier one is not it.
        guard f("kid") == accountKid(), let kid = f("kid"), let iv = f("iv"), let ct = f("ct") else { return nil }
        return VaultCrypto.unwrapWithPassword(kid: kid, iv: iv, ct: ct, wrapKey: wrapKey, accountId: account)
    }

    /// Locks the key this Mac holds with the password known here, when the account's copy isn't: the
    /// first time, and after the password was reset (vault-keys.ts `settleWithPassword`). `state` is
    /// the pull just taken in. Someone else's write in between wins; the next pull tries again.
    public func settlePassword(_ state: [JSON]) async throws {
        guard let account = harbor.accountId, let wrapKey = passwordKey(account), let raw = usableKey(),
              let current = state.first(where: { Self.keyOf($0) == Self.keys })?.object, let doc = current["value"]?.object,
              openedWithPassword(account) == nil else { return }
        let kid = VaultCrypto.keyId(of: raw), wrap = VaultCrypto.wrapWithPassword(raw, wrapKey: wrapKey, accountId: account)
        let next = doc.setting([("password", ["v": 1, "kid": .string(kid), "iv": .string(wrap.iv), "ct": .string(wrap.ct)])])
        let rev = current["rev"]?.looseInt ?? 0
        guard try await sync.push(Self.keys, baseRev: rev, value: .object(next)) == nil, harbor.accountId == account else { return }
        wrote(Self.keys, .object(next), over: rev)
    }

    private func storedKey() -> Data? {
        guard let account = harbor.accountId, let raw = secrets.string(keyName(account)).flatMap({ Data(base64Encoded: $0) }) else { return nil }
        return raw.count == 32 ? raw : nil
    }

    private func accountKid() -> String? { docs[Self.keys]?.object?["kid"]?.text }

    public func status() -> VaultStatus {
        let kid = accountKid()
        let raw = storedKey()
        guard let kid else { return raw != nil ? .ready : .off }
        guard let raw else { return .locked }
        return VaultCrypto.keyId(of: raw) == kid ? .ready : .locked
    }

    /// As `status` says `.ready`, with the keychain asked once: every opened document comes through here.
    func usableKey() -> Data? {
        guard let raw = storedKey() else { return nil }
        if let kid = accountKid(), VaultCrypto.keyId(of: raw) != kid { return nil }
        return raw
    }

    func storeKey(_ raw: Data) {
        guard let account = harbor.accountId else { return }
        secrets.set(raw.base64EncodedString(), for: keyName(account))
        harbor.shared?.write()
    }

    /// A Harbor sign-out forgets the key and the documents, as the Mac does.
    public func forget() {
        let gone = Self.forget(store, secrets)
        harbor.shared?.forgetKeys(of: gone)
        docs = JSON.Object()
        known = [:]
        written = [:]
        pending = nil
        leftBehind = [:]
    }

    /// The accounts whose keys went.
    @discardableResult
    static func forget(_ store: Store, _ secrets: Store) -> Set<String> {
        store.remove(docsKey)
        var gone: Set<String> = []
        for k in secrets.keys {
            guard let kind = ["vaultKey.", "passwordKey."].first(where: k.hasPrefix) else { continue }
            secrets.remove(k)
            gone.insert(String(k.dropFirst(kind.count)))
        }
        return gone
    }

    // MARK: Opening

    /// The profile vault keeps the binding the first vault build used; the sections add their name.
    private func context(_ account: String, _ syncId: String, _ section: String) -> String {
        section == "vault" ? "\(account)|\(syncId)" : "\(account)|\(syncId)|\(section)"
    }

    /// The plain contents of a profile's sealed section, or nil when absent or not openable here.
    func open(_ syncId: String, _ section: String) -> JSON? {
        guard let raw = usableKey(), let account = harbor.accountId, let sealed = docs["\(syncId):\(section)"]?.object else { return nil }
        return Self.openSealed(raw, context(account, syncId, section), sealed)
    }

    /// What a sealed document of this account holds, for `context`; nil when this key can't open it.
    private static func openSealed(_ raw: Data, _ context: String, _ sealed: JSON.Object) -> JSON? {
        func f(_ k: String) -> String? { sealed[k]?.text }
        guard let kid = f("kid"), let iv = f("iv"), let ct = f("ct"),
              let text = VaultCrypto.openVault(raw, context: context, kid: kid, iv: iv, ct: ct),
              let value = try? JSON(parsing: text) else { return nil }
        guard let o = value.object, o.count == 1, let z = o["z"]?.text else { return value }
        return Data(base64Encoded: z).flatMap(VaultCrypto.gunzip).flatMap { try? JSON(parsing: $0) }
    }

    // MARK: Sealed edits

    /// Puts one playback into the profile's own Continue Watching and resume point, the stores its
    /// Mac keeps for a profile that shares a Stremio login, and sends the document back (keyed per
    /// entry, so nothing is replaced whole). A finished film leaves Continue Watching as a removal.
    /// False when this Mac can't seal for the account (vault locked); a failure to send throws a `HarborError`.
    public func recordWatching(_ syncId: String, cw: JSON.Object, resumeKey: String, resume: JSON.Object, finishedMovie: Bool) async throws -> Bool {
        guard let id = cw["id"]?.text else { return false }
        let t = cw["t"]?.looseInt ?? now()
        return try await editSealed(syncId, "sealed.watching") { next in
            editWatching(&next, id: id, cw: cw, resumeKey: resumeKey, resume: resume, finishedMovie: finishedMovie, t: t)
        }
    }

    /// Ticks a finished episode (`season`/`episode`) or film as watched in the profile's own marks,
    /// and takes back an earlier "unwatched" for it.
    public func recordWatched(_ syncId: String, id: String, season: Int?, episode: Int?) async throws -> Bool {
        let t = now()
        return try await editSealed(syncId, "sealed.watched") { editWatched(&$0, id: id, season: season, episode: episode, t: t) }
    }

    /// Takes a watched mark back: an episode leaves the watched set and joins the unwatched one,
    /// which wins over Stremio's own tick; a film leaves both of its sets.
    public func recordUnwatched(_ syncId: String, id: String, season: Int?, episode: Int?) async throws -> Bool {
        let t = now()
        return try await editSealed(syncId, "sealed.watched") { editUnwatched(&$0, id: id, season: season, episode: episode, t: t) }
    }

    /// A show's episodes, all at once.
    public func recordEpisodes(_ syncId: String, id: String, _ episodes: [SeasonEpisode], on: Bool) async throws -> Bool {
        let t = now()
        return try await editSealed(syncId, "sealed.watched") { doc in
            for e in episodes {
                if on { editWatched(&doc, id: id, season: e.season, episode: e.episode, t: t) } else { editUnwatched(&doc, id: id, season: e.season, episode: e.episode, t: t) }
            }
        }
    }

    /// Takes titles off the profile's own Continue Watching (cw-dismiss.ts): a dismissal at `t`
    /// hides every entry not newer than it, so watching again brings the title back.
    public func recordDismissed(_ syncId: String, ids: [String], videoId: String?) async throws -> Bool {
        let t = now()
        return try await editSealed(syncId, "sealed.watching") { editDismissed(&$0, ids: ids, videoId: videoId, t: t) }
    }

    /// A show given up: its places go with the card.
    public func recordDropped(_ syncId: String, ids: [String]) async throws -> Bool {
        let t = now()
        return try await editSealed(syncId, "sealed.watching") { editDropped(&$0, ids: ids, t: t) }
    }

    /// Puts titles in or out of the profile's share of a library it shares with others
    /// (profile-library.ts `recordLibraryOwnership`).
    public func recordOwnership(_ syncId: String, ids: [String], on: Bool, t: Int? = nil) async throws -> Bool {
        let t = t ?? now()
        return try await editSealed(syncId, "sealed.library") { editOwnership(&$0, ids: ids, on: on, t: t) }
    }

    public func recordOwnerships(_ syncId: String, _ all: [(ids: [String], on: Bool, t: Int)]) async throws -> Bool {
        try await editSealed(syncId, "sealed.library") { doc in for o in all { editOwnership(&doc, ids: o.ids, on: o.on, t: o.t) } }
    }

    private func editSealed(_ syncId: String, _ section: String, _ change: (inout JSON.Object) -> Void) async throws -> Bool {
        try await editSealedIf(syncId, section) { change(&$0); return true }
    }

    /// Opens the profile's sealed section, lets `change` edit it (false: nothing to send), seals and
    /// sends it back, again on a conflict. False when this Mac can't seal for the account (vault
    /// locked); a failure to send (no connection, the server refusing, the section not fitting) is
    /// thrown as a `HarborError` so the caller knows the change is not in the cloud.
    func editSealedIf(_ syncId: String, _ section: String, _ change: (inout JSON.Object) -> Bool) async throws -> Bool {
        guard let raw = usableKey(), let account = harbor.accountId else { return false }
        let key = "\(syncId):\(section)"
        // The profile vault keeps the first vault build's binding and isn't packed (vault-section.ts).
        let whole = section == "vault"
        let context = context(account, syncId, section)
        func seal(_ payload: JSON.Object) -> JSON {
            let plain = JSON.object(payload).serialized
            let packed = whole ? plain : JSON.object(["z": .string(VaultCrypto.gzip(plain).base64EncodedString())]).serialized
            return VaultCrypto.sealVault(raw, context: context, plain: packed)
        }
        return try await write(key, account) { value in
            var next = JSON.Object()
            if let sealed = value?.object {
                // A document this key can't open is someone's data: never write over it.
                guard let open = Self.openSealed(raw, context, sealed)?.object else { return .shut }
                next = open
            }
            if !change(&next) { return .nothing }
            // Removal records older than 90 days, or beyond the newest 5000, go on every write
            // (keyed-merge.ts). The oldest history goes next if it still does not fit. As on the
            // Mac, what is left out here is only left out of the cloud copy: no removal record is
            // written for it, which would delete the entry on every other device.
            guard let fit = fitForSend(next, now: now(), budget: SyncLimits.budget(key), sizeOf: { seal($0).serialized.utf8.count }) else { return .tooLarge }
            return .send(seal(fit.payload), dropped: fit.dropped)
        }
    }

    /// What a change makes of a document as it is.
    private enum Step {
        /// `dropped`: how many entries stay behind because they don't fit.
        case send(JSON, dropped: Int)
        case nothing
        /// This key can't open it.
        case shut
        case tooLarge
    }

    /// Lets `step` make the next document out of the one there is (nil: none) and sends it, again on a conflict. It starts
    /// from the document as this device last knew it, which the service takes only while it is still that one. What doesn't
    /// lead to a write is never decided by that copy, but by one asked for then.
    private func write(_ key: String, _ account: String, _ step: (JSON?) -> Step) async throws -> Bool {
        func at(_ doc: JSON.Object?) -> (rev: Int, value: JSON?) { (doc?["rev"]?.looseInt ?? 0, doc?["value"]) }
        func ask() async throws -> (rev: Int, value: JSON?) { at(try await sync.state().first { Self.keyOf($0) == key }?.object) }
        let had = known[key]
        var remembered = had != nil
        var there: (rev: Int, value: JSON?)
        if let had { there = (had.rev, had.value) } else { there = try await ask() }
        var left = 4
        while left > 0 {
            switch step(there.value) {
            case .send(let doc, let dropped):
                // Someone else may have signed in meanwhile: it would go to their account.
                guard harbor.accountId == account else { return false }
                if dropped > 0 { Log.account.warning("\(key, privacy: .public) over its size limit: \(dropped) oldest entries left out") }
                guard let current = try await sync.push(key, baseRev: there.rev, value: doc) else {
                    // Nor is anything of this account kept for them.
                    guard harbor.accountId == account else { return true }
                    sentAt = now()
                    leftBehind[key] = dropped > 0 ? dropped : nil
                    wrote(key, doc, over: there.rev)
                    return true
                }
                // A copy that was behind is no other device in the way.
                if !remembered { left -= 1 }
                there = at(current)
            case _ where remembered: there = try await ask()
            case .nothing: return true
            case .shut: return false
            case .tooLarge:
                leftBehind[key] = max(1, leftBehind[key] ?? 0)
                throw tooLarge()
            }
            remembered = false
        }
        throw keptRefusing()
    }

    // MARK: The profile vault

    /// The profile's own sign-ins to other services, as its vault carries them (account-signins.ts).
    public func signins(_ syncId: String) -> [String: SigninEntry] { Self.parseSignins(open(syncId, "vault")?["signins"]) }

    /// Which sign-ins and keys the profile takes from the primary instead, with when each was chosen.
    public func sources(_ syncId: String) -> [String: SigninEntry] { Self.parseSignins(open(syncId, "vault")?["sources"]) }

    /// Puts each sign-in and choice of `mine` that changed later than the vault's copy into the
    /// profile's vault, leaving its Stremio sign-in, settings and the rest as they are.
    public func writeSignins(_ syncId: String, mine: [String: SigninEntry], choices: [String: SigninEntry]) async throws -> Bool {
        try await editSealedIf(syncId, "vault") { next in
            func merge(_ field: String, _ ours: [String: SigninEntry]) -> Bool {
                let current = next[field]?.object
                let theirs = Self.parseSignins(next[field])
                let newer = ours.filter { k, e in e.t > (theirs[k]?.t ?? -1) }
                if newer.isEmpty { return false }
                var out = current ?? JSON.Object()
                for (k, e) in newer.sorted(by: { $0.key < $1.key }) { out[k] = ["t": JSON(e.t), "v": JSON(e.v)] }
                next[field] = .object(out)
                return true
            }
            let a = merge("signins", mine)
            let b = merge("sources", choices)
            return a || b
        }
    }

    static func parseSignins(_ e: JSON?) -> [String: SigninEntry] {
        var out: [String: SigninEntry] = [:]
        for (k, v) in e?.object ?? JSON.Object() {
            guard let o = v.object, let t = o["t"]?.millis else { continue }
            // Only a string is a value; anything else reads as disconnected.
            out[k] = SigninEntry(t: t, v: o["v"]?.string)
        }
        return out
    }

    /// Seals a Stremio sign-in made on this Mac into the profile's vault, where its other devices take it up too (vault-section.ts).
    public func writeStremio(_ syncId: String, authKey: String, user: JSON.Object) async throws -> Bool {
        try await editSealed(syncId, "vault") { $0["stremio"] = ["authKey": .string(authKey), "user": .object(user)] }
    }

    /// Seals a Stremio sign-in made before the Harbor account into a profile that has none yet, so
    /// the profile's other devices sign in with it too. One the profile already has stays.
    public func adoptStremio(_ syncId: String, authKey: String, user: JSON.Object) async throws -> Bool {
        try await editSealedIf(syncId, "vault") { next in
            if next["stremio"] != nil { return false }
            next["stremio"] = ["authKey": .string(authKey), "user": .object(user)]
            return true
        }
    }

    /// The profile's own Stremio sign-in, as its devices sealed it.
    public func stremioKey(_ syncId: String) -> String? { stremioLogin(syncId)?.authKey }

    /// The same with the account it is for, to hand to another profile.
    public func stremioLogin(_ syncId: String) -> (authKey: String, user: JSON.Object)? {
        guard let s = open(syncId, "vault")?["stremio"]?.object, let key = s["authKey"]?.content else { return nil }
        return (key, s["user"]?.object ?? JSON.Object())
    }

    /// The profile's own PIN as its vault carries it; nil when it never had one.
    public func pin(_ syncId: String) -> SharedPin? { SharedPin.of(open(syncId, "vault"), "pin") }

    /// Seals a PIN set or taken off here, unless another device changed it later.
    public func writePin(_ syncId: String, _ pin: SharedPin) async throws -> Bool {
        try await editSealedIf(syncId, "vault") { next in
            if !pin.newerThan(SharedPin.of(.object(next), "pin")) { return false }
            next["pin"] = .object(pin.json)
            return true
        }
    }

    /// A child's parent PIN as its vault carries it; nil when it never had one.
    public func sharedParentPin(_ syncId: String) -> SharedPin? { SharedPin.of(open(syncId, "vault"), "parentPin") }

    /// Seals a child's PINs set or taken off here, unless another device changed them later.
    public func writeKidPins(_ syncId: String, parent: SharedPin?, own: SharedPin?) async throws -> Bool {
        try await editSealedIf(syncId, "vault") { next in
            var changed = false
            for (field, pin) in [("parentPin", parent), ("pin", own)] {
                guard let pin, pin.newerThan(SharedPin.of(.object(next), field)) else { continue }
                next[field] = .object(pin.json)
                changed = true
            }
            return changed
        }
    }

    /// Takes the parent PIN off a kid profile everywhere; false when this Mac can't open its vault.
    public func clearParentPin(_ syncId: String, now: Int? = nil) async throws -> Bool {
        let at = now ?? self.now()
        return try await editSealedIf(syncId, "vault") { next in
            guard let set = SharedPin.of(.object(next), "parentPin"), set.hash != nil else { return false }
            next["parentPin"] = .object(SharedPin(t: max(at, set.t + 1), hash: nil).json)
            return true
        }
    }

    /// The hash of the PIN a grown-up set to hold a kid profile, if any.
    public func parentPin(_ syncId: String) -> String? { parentPinOf(open(syncId, "vault")) }

    /// The profile's plain settings as its devices sync them (the `settings` section): never the machine's own.
    public func settings(_ syncId: String) -> JSON.Object? { docs["\(syncId):settings"]?.object }

    /// How the profile's Home is arranged (the `home` section, its homeRows).
    public func home(_ syncId: String) -> JSON.Object? { docs["\(syncId):home"]?.object }

    /// How its Anime page is arranged (the `anime` section, its animeRows).
    public func anime(_ syncId: String) -> JSON.Object? { docs["\(syncId):anime"]?.object }

    /// The streaming services the profile ticked (the `services` section, the `streaming` field of its settings).
    public func services(_ syncId: String) -> JSON.Object? { docs["\(syncId):services"]?.object }

    /// `doc` with those beside the settings: the primary's until the profile has ticked its own.
    public func withServices(_ syncId: String, primary: String?, _ doc: JSON.Object) -> JSON.Object {
        guard let ticked = services(syncId) ?? primary.flatMap(services) else { return doc }
        return doc.setting([("streaming", .object(ticked))])
    }

    /// A sealed setting of the profile, such as its TMDB key (vault-section.ts).
    public func sealedSetting(_ syncId: String, _ field: String) -> String? {
        open(syncId, "vault")?["settings"]?.object?[field]?.content
    }

    /// Which titles the profile put in (or took out of) the library it shares.
    public func owners(_ syncId: String) -> [String: OwnerRecord] {
        var out: [String: OwnerRecord] = [:]
        for (id, e) in storeItems(open(syncId, "sealed.library"), "owners") {
            guard let v = e["v"]?.object, let on = v["on"]?.text.flatMap({ $0 == "true" ? true : ($0 == "false" ? false : nil) }) else { continue }
            out[id] = OwnerRecord(on: on, t: v["t"]?.looseInt ?? e["t"]?.looseInt ?? 0)
        }
        return out
    }

    /// The watchlist and addons of a profile without a Stremio login (private-sections.ts `titles`, `addons`).
    public func titles(_ syncId: String) -> [KeptTitle] { titlesOf(open(syncId, "sealed.library")) }
    public func addons(_ syncId: String) -> [AddonEntry] { addonsOf(open(syncId, "sealed.library")) }

    public func recordTitle(_ syncId: String, meta: Meta, forms: [String], on: Bool) async throws -> Bool {
        let t = now()
        return try await editSealed(syncId, "sealed.library") { editTitle(&$0, meta: meta, forms: forms, on: on, t: t) }
    }

    /// Many at once, in one write.
    public func recordTitles(_ syncId: String, _ all: [(meta: Meta, forms: [String])]) async throws -> Bool {
        let t = now()
        return try await editSealed(syncId, "sealed.library") { doc in for m in all { editTitle(&doc, meta: m.meta, forms: m.forms, on: true, t: t) } }
    }

    /// Drops from the lists what has gone into the profile's Stremio account.
    public func recordCarried(_ syncId: String, titles: [String], addons: [String]) async throws -> Bool {
        let t = now()
        return try await editSealed(syncId, "sealed.library") { editCarried(&$0, titles: titles, addons: addons, t: t) }
    }

    public func recordAddons(_ syncId: String, before: [AddonEntry], after: [AddonEntry]) async throws -> Bool {
        let t = now()
        return try await editSealed(syncId, "sealed.library") { editAddons(&$0, before: before, after: after, t: t) }
    }

    /// The profile's own watched marks, as raw keys per store; empty for the primary, whose marks are Stremio's.
    public func watchedMarks(_ syncId: String) -> WatchedMarks {
        let payload = openHeld(syncId, "sealed.watched")
        func keys(_ s: String) -> Set<String> { Set(storeItems(payload, s).map(\.key)) }
        let said = Dictionary(storeItems(payload, "unwatchedAt").compactMap { e in (e.value["v"]?.millis ?? e.value["t"]?.millis).map { (e.key, $0) } }) { a, _ in a }
        return WatchedMarks(episodes: keys("episodes"), unwatched: keys("unwatched"), movies: keys("movies").union(keys("flags")), unwatchedAt: said)
    }

    /// The same marks with the time each was set, for the Stats page.
    public func watchedTimes(_ syncId: String) -> [WatchedMark] { watchedMarksOf(openHeld(syncId, "sealed.watched")) }

    /// The profile's own Continue Watching (local-cw.ts entries), newest first, without finished or dismissed ones.
    public func privateContinue(_ syncId: String, finished: Bool = false, point: @Sendable (String) -> Double?) -> [LibItem] {
        privateContinueOf(openHeld(syncId, "sealed.watching"), point: point, finished: finished) { openHeld(syncId, "sealed.watched") }
    }

    /// Where the profile last was in each title it keeps to itself, finished ones too.
    public func privatePlaces(_ syncId: String) -> [LibItem] { privatePlacesOf(openHeld(syncId, "sealed.watching")) }

    /// Every film's and episode's place the profile's vault has.
    public func keptPlaces(_ syncId: String) -> KeptPlaces { KeptPlaces(watching: openHeld(syncId, "sealed.watching")) }

    // MARK: Plain documents set here

    /// Writes the profile's plain `settings` document: `change` gets what the service holds now, or
    /// `seed()` for a profile that has none, and returns the whole next document. The Mac replaces
    /// its copy with what it pulls, so every field goes, not only the changed ones. Again on a
    /// conflict. False when there is no Harbor account to write to; a failure to send throws.
    public func writeSettings(_ syncId: String, seed: @Sendable () -> JSON.Object, change: @Sendable (JSON.Object) -> JSON.Object) async throws -> Bool {
        try await writePlain("\(syncId):settings", seed, change)
    }

    /// The same for the profile's `home` document.
    public func writeHome(_ syncId: String, change: @Sendable (JSON.Object) -> JSON.Object) async throws -> Bool {
        try await writePlain("\(syncId):home", { homeRows }, change)
    }

    public func writeAnime(_ syncId: String, change: @Sendable (JSON.Object) -> JSON.Object) async throws -> Bool {
        try await writePlain("\(syncId):anime", { JSON.Object() }, change)
    }

    /// Which streaming services the profile ticked; what isn't known among them stays.
    public func writeServices(_ syncId: String, _ ticked: JSON.Object) async throws -> Bool {
        try await writePlain("\(syncId):services", { JSON.Object() }) { $0.merging(ticked) }
    }

    func writePlain(_ key: String, _ seed: () -> JSON.Object, _ change: (JSON.Object) -> JSON.Object) async throws -> Bool {
        guard let account = harbor.accountId else { return false }
        return try await write(key, account) { value in
            let next = JSON.object(change(value?.object ?? seed()))
            return next.serialized.utf8.count > SyncLimits.limit(key) ? .tooLarge : .send(next, dropped: 0)
        }
    }

    /// Puts a key typed here (`tmdbKey` and the other sealed settings) in the profile's vault, or
    /// takes it out when nil. Another device takes a key it doesn't have yet; one it has stays.
    public func writeSealedSetting(_ syncId: String, _ field: String, _ value: String?) async throws -> Bool {
        try await editSealedIf(syncId, "vault") { next in
            var settings = next["settings"]?.object ?? JSON.Object()
            let want = value?.nilIfBlank
            if settings[field]?.text == want { return false }
            settings[field] = want.map(JSON.string)
            // As the Mac builds it: no `settings` when nothing in it holds anything.
            next["settings"] = settings.isEmpty ? nil : .object(settings)
            return true
        }
    }

    // MARK: Recovery key

    /// False when the code is not the account's recovery key.
    public func unlockWithRecovery(_ input: String) -> Bool {
        guard let account = harbor.accountId,
              let code = VaultCrypto.normalizeCode(input, length: VaultCrypto.recoveryCodeLength),
              let wrap = docs[Self.keys]?.object?["recovery"]?.object else { return false }
        func f(_ k: String) -> String? { wrap[k]?.text }
        guard let kid = f("kid"), let salt = f("salt"), let iv = f("iv"), let ct = f("ct"),
              let raw = VaultCrypto.unwrapWithRecovery(kid: kid, salt: salt, iv: iv, ct: ct, code: code, accountId: account) else { return false }
        storeKey(raw)
        return true
    }

    // MARK: Linking

    /// Asks the account's other devices for the key. Returns the code to show.
    public func requestLink(name: String) async throws -> String {
        let created = await Task.detached { VaultCrypto.createLinkRequest(name: name.take(60)) }.value
        let r = created.request
        try await editLink { requests, _ in
            requests[r.id] = ["id": .string(r.id), "pub": .string(r.pub), "name": .string(r.name), "at": JSON(r.at), "mac": .string(r.mac)]
        }
        pending = created
        return created.code
    }

    /// True once a device answered with the account's key; it is kept and the request withdrawn.
    public func checkLink() async throws -> Bool {
        guard let p = pending else { return false }
        let state = try await sync.state()
        ingest(state)
        let doc = state.first { Self.keyOf($0) == Self.link }?["value"]?.object
        guard let res = doc?["responses"]?.object?[p.request.id]?.object else { return false }
        func f(_ k: String) -> String { res[k]?.text ?? "" }
        let at = res["at"]?.looseInt ?? 0
        let (id, pub, iv, ct, mac) = (f("id"), f("pub"), f("iv"), f("ct"), f("mac"))
        guard let raw = await Task.detached(operation: {
            VaultCrypto.openLinkResponse(p, id: id, pub: pub, iv: iv, ct: ct, at: at, mac: mac)
        }).value else { return false }
        if let kid = accountKid(), VaultCrypto.keyId(of: raw) != kid { return false }
        storeKey(raw)
        try? await cancelLink()
        return true
    }

    public func cancelLink() async throws {
        guard let p = pending else { return }
        pending = nil
        try await editLink { requests, responses in
            requests[p.request.id] = nil
            responses[p.request.id] = nil
        }
    }

    /// Read, change and write the account's link document, again on a conflict. Entries older than
    /// the link lifetime drop out, as on the Mac.
    func editLink(_ change: (inout JSON.Object, inout JSON.Object) -> Void) async throws {
        var current = try await sync.state().first { Self.keyOf($0) == Self.link }?.object
        for _ in 0..<4 {
            let rev = current?["rev"]?.looseInt ?? 0
            let value = current?["value"]?.object
            let now = self.now()
            func fresh(_ k: String) -> JSON.Object {
                var out = JSON.Object()
                for (id, e) in value?[k]?.object ?? JSON.Object() {
                    if let at = e.object?["at"]?.looseInt, now - at < Self.linkTtlMs { out[id] = e }
                }
                return out
            }
            var requests = fresh("requests")
            var responses = fresh("responses")
            change(&requests, &responses)
            let next: JSON? = requests.isEmpty && responses.isEmpty ? nil : ["requests": .object(requests), "responses": .object(responses)]
            current = try await sync.push(Self.link, baseRev: rev, value: next)
            if current == nil { return }
        }
        throw keptRefusing()
    }
}
