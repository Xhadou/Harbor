import Foundation

/// A back-up file: what the current app keeps in its storage, by the same names, so that either app
/// restores what the other saved (backup.ts).
public struct BackupFile: Sendable {
    public var app: String
    public var exportedAt: String
    public var data: [String: String]
    /// The parts it says it has. Nil in the oldest files, which hold everything.
    public var sections: [BackupSection]?
    public var sealed: SealedEntries?

    public init(app: String, exportedAt: String, data: [String: String], sections: [BackupSection]?, sealed: SealedEntries? = nil) {
        self.app = app; self.exportedAt = exportedAt; self.data = data; self.sections = sections; self.sealed = sealed
    }

    /// Why a file can't be restored, in the app's words.
    public enum Problem: String, Error, Sendable {
        case notJSON = "That file is not valid JSON."
        case unknown = "Unrecognized file."
        case otherKind = "This is not a Harbor backup file."
        case noData = "This backup has no data in it."
        case nothing = "This backup contained nothing restorable."
    }

    static let playlists = "harbor.iptv.playlists.v1"

    /// Whether a stored key is anyone's setup, rather than this installation's or this account's own.
    public static func portable(_ key: String) -> Bool {
        guard key.hasPrefix("harbor.") else { return false }
        if key == "harbor.auth" || key == "harbor.together.clientId" || key == "harbor.together.lastRoom" || key == "harbor.removed-features.purged.v1" { return false }
        return !["harbor.update.", "harbor.auth.", "harbor.account.", "harbor.parked-secrets.v1.", "harbor.vault-password.",
                 "harbor.manga", "harbor.ratings.", "harbor.ratingposters."].contains(where: key.hasPrefix)
    }

    public var savedAt: Date? {
        [true, false].lazy.compactMap { try? Date.ISO8601FormatStyle(includingFractionalSeconds: $0).parse(exportedAt) }.first
    }

    // MARK: Making one

    /// A file of `entries` with only the parts in `wanted`. Without the passphrase nothing secret can be in it.
    public static func make(_ entries: [String: String], wanted: [BackupSection], passphrase: String?, app: String, now: Date = .now) throws -> BackupFile {
        let wanted = BackupSection.allCases.filter(wanted.contains)
        var data = entries.filter { portable($0.key) && !$0.key.hasPrefix("harbor.vault-key.") && wanted.contains(BackupSection.of($0.key)) }
        var secret: [String: String] = [:]
        let addresses = addonAddresses(entries)
        for (k, full) in data where !BackupSection.of(k).secret {
            let (open, parts) = inTheOpen(k, full, addresses)
            guard !parts.isEmpty else { continue }
            data[k] = open
            if parts.allSatisfy(wanted.contains) { secret[k] = full }
        }
        for (k, v) in data where BackupSection.of(k).secret { secret[k] = v; data[k] = nil }
        var out = BackupFile(app: app, exportedAt: now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)), data: data, sections: wanted)
        guard !secret.isEmpty else { return out }
        guard let passphrase, !passphrase.isEmpty else { throw PassphraseNeeded() }
        out.sealed = SealedEntries(secret, passphrase: passphrase)
        return out
    }

    public struct PassphraseNeeded: Error {}

    /// The parts `entries` has something for.
    public static func parts(_ entries: [String: String]) -> [BackupSection] {
        var held = Set(entries.keys.filter(portable).map(BackupSection.of))
        for (k, v) in entries where portable(k) && !BackupSection.of(k).secret { held.formUnion(inTheOpen(k, v, []).parts) }
        return BackupSection.allCases.filter(held.contains)
    }

    /// What of an entry can be read by anyone who has the file (nil: nothing), and the parts that must be wanted for all of it to be saved, sealed.
    private static func inTheOpen(_ key: String, _ full: String, _ addresses: [String]) -> (open: String?, parts: [BackupSection]) {
        var open: String? = full, parts: [BackupSection] = []
        func step(_ part: BackupSection, _ next: String?) {
            if next != open { parts.append(part) }
            open = next
        }
        if key == playlists || key.hasPrefix(playlists + ".") { step(.iptvCredentials, withoutXtream(full)) }
        if key == "harbor.settings" || key.hasPrefix("harbor.settings.") { step(.webhooks, withoutWebhooks(full)) }
        // Wherever else an addon's address may have ended up.
        if let now = open { step(.addons, addresses.reduce(now) { $0.replacing($1, with: "") }) }
        return (open, parts)
    }

    /// Settings without the webhooks when those hold an address: whoever has it can post to the channel.
    static func withoutWebhooks(_ raw: String) -> String {
        guard var o = (try? JSON(parsing: raw))?.object, o["webhooks"]?.object?.contains(where: { $0.value.string?.nilIfBlank != nil }) == true else { return raw }
        o["webhooks"] = nil
        return JSON.object(o).serialized
    }

    /// The addon addresses in `entries` that say more than a host, longest first, without `/manifest.json`.
    static func addonAddresses(_ entries: [String: String]) -> [String] {
        var found: Set<String> = []
        func add(_ at: String?) {
            guard var base = at?.removeSuffix("/manifest.json") else { return }
            while base.hasSuffix("/") { base.removeLast() }
            if base.contains(/^\w+:\/\/[^\/?]+[\/?]./) || base.contains(/^\w+:\/\/[^\/]*@/) { found.insert(base) }
        }
        for (k, v) in entries where BackupSection.of(k) == .addons {
            for e in (try? JSON(parsing: v))?.array ?? [] {
                add(e.string)
                for f in ["transportUrl", "url"] { add(e[f]?.string) }
                for u in e["urls"]?.array ?? [] { add(u.string) }
            }
        }
        return found.sorted { ($0.count, $0) > ($1.count, $1) }
    }

    /// The playlists without those that hold a password; nil when none are left. What can't be read stays as it is.
    static func withoutXtream(_ raw: String) -> String? {
        guard let all = (try? JSON(parsing: raw))?.array else { return raw }
        let left = all.filter { p in
            p["kind"]?.string != "xtream" && p["xtream"]?.object == nil
                && ![p["url"], p["epgUrl"]].contains { $0?.string.map(addressHasPassword) ?? false }
        }
        return left.isEmpty ? nil : left.count == all.count ? raw : JSON.array(left).serialized
    }

    /// Many plain playlist links are a provider's sign-in written out: `?username=…&password=…`, or `user:password@` before the host.
    static func addressHasPassword(_ at: String) -> Bool {
        at.contains(/[?&]password=[^&]/.ignoresCase()) || at.contains(/^\w+:\/\/[^\/@]*:[^\/@]*@/)
    }

    public var text: String {
        var o: JSON.Object = [
            "format": "harbor-backup", "version": 1, "app": .string(app), "exportedAt": .string(exportedAt),
            "data": .object(JSON.Object(data.sorted { $0.key < $1.key }.map { ($0.key, .string($0.value)) })),
        ]
        if let sections { o["sections"] = .array(sections.map { .string($0.rawValue) }) }
        if let sealed { o["sealed"] = sealed.json }
        return JSON.object(o).serialized
    }

    // MARK: Reading one

    public init(parsing text: String) throws(Problem) {
        guard let json = try? JSON(parsing: text) else { throw .notJSON }
        guard json.object != nil || json.array != nil else { throw .unknown }
        guard json["format"]?.string == "harbor-backup" else { throw .otherKind }
        guard let held = json["data"], held.object != nil || held.array != nil else { throw .noData }
        var data: [String: String] = [:]
        for (k, v) in held.object ?? JSON.Object() where Self.portable(k) { if let v = v.string { data[k] = v } }
        let sealed = SealedEntries(json["sealed"])
        if data.isEmpty && sealed == nil { throw .nothing }
        let listed = json["sections"]?.array, known = listed?.compactMap { $0.string.flatMap(BackupSection.init) } ?? []
        self.init(app: json["app"]?.string ?? "unknown", exportedAt: json["exportedAt"]?.string ?? "", data: data,
                  // A file that listed only a part that no longer exists isn't one that holds everything.
                  sections: !known.isEmpty ? known : listed?.isEmpty == false ? [.other] : nil, sealed: sealed)
    }

    /// The file with its sealed sign-ins opened into `data`.
    public func opened(_ passphrase: String) throws -> BackupFile {
        guard let sealed else { return self }
        var out = self
        out.sealed = nil
        for (k, v) in try sealed.open(passphrase) where Self.portable(k) { out.data[k] = v }
        return out
    }
}
