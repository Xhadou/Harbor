import Foundation

/// Changing hands (parked-data.ts). When an account signs in on a Mac that holds another account's things, those
/// are put away under their owner before the app starts, and the newcomer's own come out if they were here
/// before. Nothing is lost, unsent changes included, and neither account can see the other's. Deleting an account
/// clears its things by the same road.
///
/// It runs at launch, before anything is drawn, because by then nothing holds a copy in memory that it could
/// write back afterwards. Every step can be done again: a quit or a crash in the middle is carried on from
/// where it stood, and nothing leaves its place before it is safe in the other.
public struct ParkedAccounts {
    public enum Outcome: Equatable, Sendable {
        case nothing
        /// Another account's things are in place now, and `arrived`: someone is signed in over them.
        case changed(arrived: Bool)
        /// They could not be put away: all still here and untouched, so nobody was let in over it.
        case failed
    }

    struct Failure: Error {}

    /// What belongs to this installation or to the change itself, whoever is signed in.
    static let deviceKeys: Set<String> = [
        DeviceOwner.owner, DeviceOwner.change, DeviceOwner.away, DeviceOwner.arriving, DeviceOwner.gone, FirstRun.key, NewInstall.key, "harborKnown", UpdateChannel.key,
        "update.dismissed", "update.pending", "harbor.together.clientId", HarborAccount.tokenAt, SharedSession.refreshedAt, SharedSession.left, SharedSession.erasedHere,
        "usage.mobileLimitGb", "usage.atLimit",
    ]
    /// A key of an account is that account's by name, and forgotten when it signs out. "secrets" is the item of the app before this one.
    static let deviceSecrets = ["harborToken", "harborRefresh", DeviceOwner.arriving, "secrets"], ownSecrets = ["vaultKey.", "passwordKey.", parkedSecrets]
    static let parkedSecrets = "parked."
    /// What the app can do without anybody (the engine, its models, logs), and the files of the app before this one.
    static let deviceFiles: Set<String> = [
        "Accounts", "engine", "shaders", "anime4k", "asr", "moonshine", "capstan", "crash-recovery", PlayerLog.name, QuitMenu.menuFile, QuitMenu.choiceFile,
        "settings.json", "secrets.json", "usage.json",
    ]

    let store: Store
    /// Kept beside `store`, by a name of their own.
    let others: [String: Store]
    let secrets: Store
    let folder: URL
    /// Has what was stored so far written down for good.
    let flush: () -> Void
    private let files = FileManager.default

    public init(store: Store, others: [String: Store] = [:], secrets: Store, folder: URL, flush: @escaping () -> Void = {}) {
        self.store = store; self.others = others; self.secrets = secrets; self.folder = folder; self.flush = flush
    }

    private var owner: DeviceOwner { DeviceOwner(store: store, secrets: secrets) }

    /// Carries out the change of owner that a sign-in or a deletion asked for.
    public func settle() -> Outcome {
        for id in owner.goneAway { erase(id) }
        store.remove(DeviceOwner.gone)
        guard var c = owner.pending else { return .nothing }
        let language = store.string("uiLanguage")
        do {
            if c.stage == nil {
                try park(c.from)
                owner.note(c.from, away: true)
                c.stage = .parked
                advance(c)
            }
        } catch {
            Log.account.error("another account's things could not be put away: \(Log.kind(error), privacy: .public)")
            comeBack(c.from)
            owner.dropHeld()
            owner.write(nil)
            flush()
            return .failed
        }
        if c.stage == .parked {
            clear(c)
            c.stage = .cleared
            advance(c)
        }
        let returning = c.to.map(bringBack) ?? false
        // An account that is new here starts in the language the person before it was reading.
        if !returning, let language { store.set(language, for: "uiLanguage") }
        flush()
        let arrives = c.to != nil && owner.held?.id == c.to
        owner.finish(c)
        flush()
        if returning, let to = c.to { drop(to) }
        if c.erases { erase(c.from) }
        return .changed(arrived: arrives)
    }

    /// All that is put away of an account that is gone.
    private func erase(_ account: String) {
        secrets.remove(Self.parkedSecrets + account)
        try? files.removeItem(at: place(account))
        owner.note(account, away: false)
    }

    private func advance(_ c: DeviceOwner.Change) {
        owner.write(c)
        flush()
    }

    // MARK: Where things are put

    /// Ids come from the service; whatever they hold, the folder stays one name inside "Accounts".
    static func name(_ account: String) -> String {
        account.isEmpty ? "unclaimed" : account.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_"))) ?? "unclaimed"
    }

    func place(_ account: String) -> URL { folder.appending(path: "Accounts/\(Self.name(account))", directoryHint: .isDirectory) }
    private func book(_ account: String) -> URL { place(account).appending(path: "kept.json") }
    private func shelf(_ account: String) -> URL { place(account).appending(path: "files", directoryHint: .isDirectory) }

    private var stores: [String: Store] { others.merging(["": store]) { $1 } }

    private func personal(_ name: String, _ s: Store) -> [String: String] {
        var out: [String: String] = [:]
        for k in s.keys where !(name.isEmpty && Self.deviceKeys.contains(k)) { if let v = s.string(k) { out[k] = v } }
        return out
    }

    private var personalSecrets: [String: String] {
        var out: [String: String] = [:]
        for k in secrets.keys where !Self.deviceSecrets.contains(k) && !Self.ownSecrets.contains(where: k.hasPrefix) { if let v = secrets.string(k) { out[k] = v } }
        return out
    }

    private func personalFiles(in place: URL) throws -> [String] {
        try files.contentsOfDirectory(atPath: place.path(percentEncoded: false)).filter { !$0.hasPrefix(".") && !Self.deviceFiles.contains($0) }.sorted()
    }

    // MARK: Away

    /// A copy of what is stored, read back to be sure of it, then the files, each by its name alone.
    private func park(_ account: String) throws {
        try files.createDirectory(at: shelf(account), withIntermediateDirectories: true)
        // One from before that could not be read is not written over.
        if files.fileExists(atPath: book(account).path(percentEncoded: false)), (try? read(account)) == nil {
            try files.moveItem(at: book(account), to: place(account).appending(path: "kept-\(UUID().uuidString).json"))
        }
        let kept = stores.reduce(into: [String: [String: String]]()) { $0[$1.key] = personal($1.key, $1.value) }
        try JSONEncoder().encode(kept).write(to: book(account), options: .atomic)
        try? files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: book(account).path(percentEncoded: false))
        guard try read(account) == kept else { throw Failure() }
        let own = personalSecrets, text = String(decoding: try JSONEncoder().encode(own), as: UTF8.self)
        secrets.set(text, for: Self.parkedSecrets + account)
        guard keptSecrets(account) == own else { throw Failure() }
        for f in try personalFiles(in: folder) { try move(folder.appending(path: f), to: shelf(account).appending(path: f), of: account) }
    }

    private func read(_ account: String) throws -> [String: [String: String]] {
        try JSONDecoder().decode([String: [String: String]].self, from: Data(contentsOf: book(account)))
    }

    private func keptSecrets(_ account: String) -> [String: String]? {
        secrets.string(Self.parkedSecrets + account).flatMap { try? JSONDecoder().decode([String: String].self, from: Data($0.utf8)) }
    }

    /// Putting away went wrong: the files that had gone are put back where they were.
    private func comeBack(_ account: String) {
        for f in (try? personalFiles(in: shelf(account))) ?? [] { try? move(shelf(account).appending(path: f), to: folder.appending(path: f), of: account) }
    }

    /// Something of that name there already is set aside, never written over.
    private func move(_ from: URL, to: URL, of account: String) throws {
        if files.fileExists(atPath: to.path(percentEncoded: false)) {
            let aside = place(account).appending(path: "aside/\(UUID().uuidString)", directoryHint: .isDirectory)
            try files.createDirectory(at: aside, withIntermediateDirectories: true)
            try files.moveItem(at: to, to: aside.appending(path: to.lastPathComponent))
        }
        try files.moveItem(at: from, to: to)
    }

    /// Only what is safe with its owner goes from its place, or everything of an account that is gone.
    private func clear(_ c: DeviceOwner.Change) {
        let kept = try? read(c.from), sealed = keptSecrets(c.from)
        for (name, s) in stores {
            for (k, v) in personal(name, s) where c.erases || kept?[name]?[k] == v { s.remove(k) }
        }
        for (k, v) in personalSecrets where c.erases || sealed?[k] == v { secrets.remove(k) }
        guard c.erases else { return }
        for f in (try? personalFiles(in: folder)) ?? [] { try? files.removeItem(at: folder.appending(path: f)) }
    }

    // MARK: Back

    private func bringBack(_ account: String) -> Bool {
        guard files.fileExists(atPath: book(account).path(percentEncoded: false)) else { return false }
        do {
            for (name, values) in try read(account) { if let s = stores[name] { for (k, v) in values { s.set(v, for: k) } } }
            for (k, v) in keptSecrets(account) ?? [:] { secrets.set(v, for: k) }
            for f in try personalFiles(in: shelf(account)) { try move(shelf(account).appending(path: f), to: folder.appending(path: f), of: account) }
            return true
        } catch {
            // What couldn't be read stays where it is.
            Log.account.error("an account's things could not be brought back: \(Log.kind(error), privacy: .public)")
            return false
        }
    }

    /// The copy of what is in its place again. What was never brought back stays, and so does what was set aside.
    private func drop(_ account: String) {
        secrets.remove(Self.parkedSecrets + account)
        try? files.removeItem(at: book(account))
        // Empty folders only.
        for f in [shelf(account), place(account)] {
            if let left = try? files.contentsOfDirectory(atPath: f.path(percentEncoded: false)), left.allSatisfy({ $0 == ".DS_Store" }) { try? files.removeItem(at: f) }
        }
    }
}
