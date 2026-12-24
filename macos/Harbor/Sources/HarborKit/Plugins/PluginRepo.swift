import Foundation

/// Why a repository or a plugin was turned away, by the released app's codes (PluginError).
public struct PluginError: Error, Hashable, Sendable {
    public enum Code: String, Sendable {
        case onlyHttps = "only-https", noAnswer = "no-answer", fetchFailed = "fetch-failed", notARepo = "not-a-repo", stremioAddon = "stremio-addon"
        case androidExtensions = "android-extensions", alreadyAdded = "already-added", notStreamPlugin = "not-stream-plugin", tooLarge = "too-large", checksum
        case startFailed = "start-failed"
        /// Lists of other apps' extensions, by their names.
        case tachiyomi, paperback
    }

    public let code: Code
    public let detail: String
    public init(_ code: Code, _ detail: String = "") { self.code = code; self.detail = detail }
}

/// What a repository offers (StreamRepoEntry).
public struct PluginEntry: Codable, Hashable, Sendable, Identifiable {
    public var id: String, name: String, version: String
    var entry: String, sha256: String?
    public var icon: String?, description: String?, author: String?
    public var lang: [String], types: [String], idPrefixes: [String], hosts: [String]
    public var settings: Bool, nsfw: Bool, enabled: Bool
    public var timeoutMs: Double?
    /// Written for another app and run through the shims (provider-compat).
    public var script: Bool
    public var note: String?
    /// Its code was compared with the manifest's checksum.
    public var isVerified: Bool { sha256 != nil }
}

public struct PluginRepo: Codable, Hashable, Sendable, Identifiable {
    public var url: String, name: String
    public var homepage: String?
    public var script: Bool
    public var entries: [PluginEntry]
    public var checkedAt: Date = .distantPast
    public var failed = false
    /// It doesn't say what its plugins are for.
    var untyped = false
    public var id: String { url }
    public var host: String { URL(string: url)?.host() ?? "" }
}

extension PluginRepo {
    /// "a, b c": each once.
    public static func links(_ text: String) -> [String] {
        var out: [String] = []
        for part in text.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init) where !out.contains(part) { out.append(part) }
        return out
    }

    /// The manifest's address from any link to it; a GitHub page becomes the file behind it.
    static func address(_ raw: String) throws -> String {
        var text = JS.trim(raw)
        if text.isEmpty { throw PluginError(.onlyHttps) }
        if text.lowercased().hasPrefix("cloudstreamrepo://") { throw PluginError(.androidExtensions) }
        if text.prefixMatch(of: /[A-Za-z][A-Za-z0-9+.\-]*:\/\//) == nil { text = "https://" + text }
        guard let url = PluginFence.url(text), url.scheme == "https", var c = URLComponents(url: url, resolvingAgainstBaseURL: true) else { throw PluginError(.onlyHttps) }
        let parts = c.percentEncodedPath.split(separator: "/").map(String.init)
        if c.host == "github.com", parts.count >= 2 {
            let repo = parts[1].hasSuffix(".git") ? String(parts[1].dropLast(4)) : parts[1]
            let onBranch = parts.count >= 4 && ["tree", "blob"].contains(parts[2])
            c.host = "raw.githubusercontent.com"
            c.port = nil
            c.user = nil
            c.password = nil
            c.percentEncodedPath = "/\(parts[0])/\(repo)/" + (onBranch ? [parts[3], parts.dropFirst(4).joined(separator: "/")] : ["HEAD", parts.dropFirst(2).joined(separator: "/")]).joined(separator: "/")
        }
        c.fragment = nil
        if !c.percentEncodedPath.lowercased().hasSuffix(".json") {
            while c.percentEncodedPath.hasSuffix("/") { c.percentEncodedPath.removeLast() }
            c.percentEncodedPath += "/manifest.json"
        }
        guard let out = c.string else { throw PluginError(.onlyHttps) }
        return out
    }

    /// The branches a repository without one named may keep it on.
    static func candidates(_ url: String) -> [String] {
        guard let m = url.wholeMatch(of: /(https:\/\/raw\.githubusercontent\.com\/[^\/]+\/[^\/]+\/)HEAD\/(.*)/) else { return [url] }
        return ["\(m.1)main/\(m.2)", "\(m.1)master/\(m.2)", url]
    }

    static func title(_ name: String, _ url: String) -> String {
        if !name.isEmpty, name != "Repository" { return name }
        guard let u = URL(string: url), let host = u.host()?.lowercased() else { return "" }
        let parts = u.path(percentEncoded: true).split(separator: "/").map(String.init)
        if host.hasSuffix("githubusercontent.com") || host == "github.com" || host.hasSuffix("gitlab.com"), parts.count >= 2 {
            return parts[0] + "/" + (parts[1].hasSuffix(".git") ? String(parts[1].dropLast(4)) : parts[1])
        }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// FNV-1a over the address, in base 36.
    static func key(_ url: String) -> String {
        String(url.utf16.reduce(UInt32(0x811c9dc5)) { ($0 ^ UInt32($1)) &* 0x01000193 }, radix: 36)
    }

    public static func pluginId(_ repo: String, _ entry: String) -> String { "plugin:\(key(repo)).\(entry)" }

    /// manifest.ts `parseStreamRepoManifest`: this app's own manifests and those of provider scripts.
    static func read(_ json: JSON, at url: String) throws -> PluginRepo {
        let o = json.object ?? JSON.Object()
        func has(_ e: JSON, _ key: String) -> Bool { e.object.map { $0.keys.contains(key) } ?? false }
        func made(_ script: Bool, _ list: [JSON], _ entry: (JSON.Object, String) -> PluginEntry?) -> PluginRepo {
            PluginRepo(url: url, name: title(word(o["name"]), url), homepage: some(o["homepage"]), script: script, entries: list.compactMap { $0.object.flatMap { entry($0, url) } })
        }
        if let scrapers = o["scrapers"]?.array ?? json.array.flatMap({ $0.contains { has($0, "filename") } ? $0 : nil }) { return made(true, scrapers, script) }
        let plugins = o["plugins"]?.array
        let android = o["pluginLists"]?.array != nil || (json.array ?? plugins ?? []).contains { e in
            e["url"]?.string?.lowercased().firstMatch(of: /\.cs3(\?|#|$)/) != nil || (e["internalName"]?.string != nil && e["apiVersion"]?.double != nil)
        }
        if android { throw PluginError(.androidExtensions) }
        if let plugins {
            let type = word(o["type"])
            guard type.isEmpty || type == "stream" else { throw PluginError(.notARepo) }
            var repo = made(false, plugins, own)
            repo.untyped = type.isEmpty
            return repo
        }
        let addon = o["id"]?.string != nil && o["version"]?.string != nil && o["resources"]?.array != nil && o["types"]?.array != nil
        throw PluginError(addon ? .stremioAddon : foreign(json) ?? .notARepo)
    }

    /// Whose list it is when it is a manga reader's: Tachiyomi's and Mihon's name Android packages, Paperback's
    /// says when it was built.
    private static func foreign(_ json: JSON) -> PluginError.Code? {
        let o = json.object, list = json.array ?? o?["extensions"]?.array ?? []
        if list.contains(where: { $0["pkg"]?.string != nil && $0["apk"]?.string != nil }) || o?["meta"]?["signingKeyFingerprint"]?.string != nil { return .tachiyomi }
        if o?["buildTime"] != nil, let sources = o?["sources"]?.array, sources.contains(where: { $0["id"]?.string != nil && $0["version"]?.string != nil }) { return .paperback }
        return nil
    }

    private static func own(_ o: JSON.Object, _ base: String) -> PluginEntry? {
        let id = word(o["id"]), name = word(o["name"]), file = word(o["entry"]), sum = word(o["sha256"]).lowercased(), prefixes = words(o["idPrefixes"])
        guard !id.isEmpty, !name.isEmpty, !file.isEmpty, let entry = PluginFence.url(file, from: URL(string: base)) else { return nil }
        let time = o["timeoutMs"]?.double
        return PluginEntry(
            id: id, name: name, version: some(o["version"]) ?? "0", entry: entry.absoluteString, sha256: sum.wholeMatch(of: /[0-9a-f]{64}/) == nil ? nil : sum,
            icon: some(o["icon"]), description: some(o["description"]), author: some(o["author"]), lang: words(o["lang"]), types: types(o["types"]),
            idPrefixes: prefixes.isEmpty ? ["tt", "tmdb:"] : prefixes, hosts: words(o["hosts"]).map { $0.lowercased() }, settings: o["settings"] == true, nsfw: o["nsfw"] == true,
            enabled: o["enabled"] != false, timeoutMs: time.flatMap { $0 > 0 ? min($0, 60_000) : nil }, script: false, note: nil)
    }

    private static func script(_ o: JSON.Object, _ base: String) -> PluginEntry? {
        let file = word(o["filename"]), id = some(o["id"]) ?? file.replacing(/\.[A-Za-z0-9]+$/, with: "")
        guard !id.isEmpty, !file.isEmpty, let entry = PluginFence.url(file, from: URL(string: base)) else { return nil }
        let formats = [words(o["formats"]), words(o["supportedFormats"])].first { !$0.isEmpty } ?? []
        let note = [formats.joined(separator: ", "), o["limited"] == true ? "limited" : "", word(o["notes"])].filter { !$0.isEmpty }.joined(separator: " · ")
        return PluginEntry(
            id: id, name: some(o["name"]) ?? id, version: some(o["version"]) ?? "0", entry: entry.absoluteString, sha256: nil, icon: some(o["logo"]) ?? some(o["icon"]),
            description: some(o["description"]), author: some(o["author"]), lang: words(o["contentLanguage"]), types: types(o["supportedTypes"]), idPrefixes: ["tt", "tmdb:"], hosts: [],
            settings: o["hasSettings"] == true, nsfw: o["nsfw"] == true || o["adult"] == true, enabled: o["enabled"] != false, timeoutMs: nil, script: true, note: note.isEmpty ? nil : note)
    }

    private static func word(_ j: JSON?) -> String { j?.string.map(JS.trim) ?? "" }
    private static func some(_ j: JSON?) -> String? { let w = word(j); return w.isEmpty ? nil : w }
    private static func words(_ j: JSON?) -> [String] {
        if let a = j?.array { return a.compactMap(\.string).filter { !JS.trim($0).isEmpty } }
        return some(j).map { [$0] } ?? []
    }

    private static func types(_ j: JSON?) -> [String] {
        var out: [String] = []
        for t in words(j) {
            let type: String? = switch t.lowercased() {
            case "movie", "movies", "film": "movie"
            case "tv", "series", "show", "shows", "other": "series"
            default: nil
            }
            if let type, !out.contains(type) { out.append(type) }
        }
        return out.isEmpty ? ["movie", "series"] : out
    }
}

/// A plugin on this Mac (InstalledStreamPlugin). Its code and that of the version before lie beside
/// this in files of their own (`PluginShelf`).
public struct InstalledPlugin: Codable, Hashable, Sendable, Identifiable {
    public struct Version: Codable, Hashable, Sendable { public var version: String, hash: String }

    public var id: String, repoUrl: String, repoName: String
    public var entry: PluginEntry
    public var hash: String
    public var enabled = true
    public var installedAt: Date
    public var previous: Version?
    public var values = JSON.Object()
    /// Those lie in the keychain.
    public var secretKeys: [String] = []
    public var failures = 0
    /// Switched off by its repository, or gone from it.
    public var repoDisabled = false, listed = true
    public var filesChanged = false
    public var updateVersion: String?

    public var paused: Bool { failures >= 3 }

    /// Asked for sources: on, not stood down, and fit for whom it is for.
    public func runs(adult: Bool) -> Bool { enabled && !repoDisabled && !paused && listed && !filesChanged && (adult || !entry.nsfw) }

    enum CodingKeys: String, CodingKey { case id, repoUrl, repoName, entry, hash, enabled, installedAt, previous, values, secretKeys, failures, repoDisabled, listed, updateVersion }

    public init(repo: PluginRepo, entry: PluginEntry, hash: String, before: InstalledPlugin?) {
        id = PluginRepo.pluginId(repo.url, entry.id)
        repoUrl = repo.url
        repoName = repo.name
        self.entry = entry
        self.hash = hash
        enabled = before?.enabled ?? true
        installedAt = before?.installedAt ?? Date()
        previous = before.map { Version(version: $0.entry.version, hash: $0.hash) }
        values = before?.values ?? JSON.Object()
        secretKeys = before?.secretKeys ?? []
        repoDisabled = !entry.enabled
    }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); repoUrl = try c.decode(String.self, forKey: .repoUrl); repoName = try c.decode(String.self, forKey: .repoName)
        entry = try c.decode(PluginEntry.self, forKey: .entry); hash = try c.decode(String.self, forKey: .hash)
        enabled = try c.decode(Bool.self, forKey: .enabled); installedAt = try c.decode(Date.self, forKey: .installedAt)
        previous = try c.decodeIfPresent(Version.self, forKey: .previous)
        values = try JSON(parsing: c.decode(String.self, forKey: .values)).object ?? JSON.Object()
        secretKeys = try c.decode([String].self, forKey: .secretKeys); failures = try c.decode(Int.self, forKey: .failures)
        repoDisabled = try c.decode(Bool.self, forKey: .repoDisabled); listed = try c.decode(Bool.self, forKey: .listed)
        updateVersion = try c.decodeIfPresent(String.self, forKey: .updateVersion)
    }

    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(repoUrl, forKey: .repoUrl); try c.encode(repoName, forKey: .repoName)
        try c.encode(entry, forKey: .entry); try c.encode(hash, forKey: .hash); try c.encode(enabled, forKey: .enabled); try c.encode(installedAt, forKey: .installedAt)
        try c.encodeIfPresent(previous, forKey: .previous); try c.encode(JSON.object(values).serialized, forKey: .values)
        try c.encode(secretKeys, forKey: .secretKeys); try c.encode(failures, forKey: .failures)
        try c.encode(repoDisabled, forKey: .repoDisabled); try c.encode(listed, forKey: .listed); try c.encodeIfPresent(updateVersion, forKey: .updateVersion)
    }
}
