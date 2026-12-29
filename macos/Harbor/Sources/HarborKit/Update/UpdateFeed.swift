import Foundation

/// Harbor for the Mac comes as two apps in one place: this one, and the web view in a Tauri shell. `Info.plist` says
/// which as `HarborEdition`.
public enum HarborEdition: String, Sendable {
    case swift, react

    /// Its feed beside its archive, in every release that has it.
    public var feed: String {
        switch self { case .swift: "latest-swift.json"; case .react: "latest.json" }
    }
}

/// Where this build's updates come from and whose signature they need.
public struct UpdateSource: Sendable {
    public var feed: URL
    /// The React edition's feed, signed with the same key.
    public var other: URL?
    public var key: String
    /// Every release there is, as GitHub lists them; each has its own feed beside its archive.
    public var list: URL?
    public var downloads: URL?

    /// The released app's; the key is the React edition's too (tauri.macos.conf.json).
    public static let released = UpdateSource(
        feed: latest.appending(path: HarborEdition.swift.feed), other: latest.appending(path: HarborEdition.react.feed),
        key: "dW50cnVzdGVkIGNvbW1lbnQ6IG1pbmlzaWduIHB1YmxpYyBrZXk6IDhGQjkzOTBBMjYxNUQ2OTUKUldTVjFoVW1Dam01ajJHVWZsMEVTdEQwbDZRY25MTzBtYXFnM056MHhCZi9KdVFXd3FOVS8vQkkK",
        list: URL(string: "https://api.github.com/repos/Xhadou/Harbor/releases?per_page=100")!, downloads: URL(string: "https://github.com/Xhadou/Harbor/releases/download")!)

    private static let latest = URL(string: "https://github.com/Xhadou/Harbor/releases/latest/download")!

    public init(feed: URL, other: URL? = nil, key: String, list: URL? = nil, downloads: URL? = nil) {
        self.feed = feed; self.other = other; self.key = key; self.list = list; self.downloads = downloads
    }

    /// Nil for a build that is not the released one: an update would put the release in its place.
    /// A build packaged with a feed and key of its own (package-app.sh) follows those.
    public init?(bundleId: String?, info: [String: Any]) {
        func url(_ k: String) -> URL? { (info[k] as? String).flatMap(URL.init(string:)) }
        if let feed = url("HarborUpdateFeed"), let key = info["HarborUpdateKey"] as? String {
            self.init(feed: feed, other: url("HarborUpdateOther"), key: key, list: url("HarborUpdateList"), downloads: url("HarborUpdateDownloads"))
        } else if bundleId == "app.harbor.mac" {
            self = .released
        } else { return nil }
    }
}

/// One release as its feed tells it.
public struct UpdateRelease: Hashable, Sendable {
    public struct Archive: Hashable, Sendable { public var url: URL; public var signature: String }

    public var version: String
    public var notes: String?
    /// Nil when the release has nothing for this Mac to install by itself.
    public var archive: Archive?

    public init(version: String, notes: String?, archive: Archive?) { self.version = version; self.notes = notes; self.archive = archive }

    public static let page = URL(string: "https://github.com/Xhadou/Harbor/releases")!

    /// `secure`: the feed came over https, and so must the archive.
    public init?(json: JSON, secure: Bool = true) {
        guard let version = json["version"]?.string.map({ $0.hasPrefix("v") ? String($0.dropFirst()) : $0 }), UpdateVersion(version) != nil else { return nil }
        self.version = version
        notes = json["notes"]?.string?.nilIfBlank
        let entry = json["platforms"]?["darwin-aarch64-app"] ?? json["platforms"]?["darwin-aarch64"]
        if let url = entry?["url"]?.string.flatMap(URL.init(string:)), let signature = entry?["signature"]?.string, !secure || url.scheme == "https" {
            archive = Archive(url: url, signature: signature)
        }
    }

    /// What changed, line by line: the page's lists, without how to install by hand (update-notes.ts).
    public static func lines(_ notes: String?) -> [String] {
        func plain(_ s: Substring) -> String {
            String(s).replacing(/\[([^\]]+)\]\([^)]*\)/) { String($0.1) }.replacing(/(\*\*|__|`)/, with: "").trimmingCharacters(in: .whitespaces)
        }
        let lines = (notes ?? "").split(whereSeparator: \.isNewline).map { $0.trimmingPrefix(while: \.isWhitespace) }
        let listed = lines.compactMap { $0.wholeMatch(of: /[*+-]\s+(.+)/).map { plain($0.1) } }.filter { !$0.isEmpty }
        if !listed.isEmpty { return listed }
        return lines.filter { $0.firstMatch(of: /^(#|-{3,}$)/) == nil }.map(plain)
            .filter { !$0.isEmpty && $0.firstMatch(of: /^(download|requirements|first launch|sha-?256)\b/.ignoresCase()) == nil }
    }
}

/// A release in GitHub's list that holds this edition. The TV app's and the iPhone's are in it too, and those from before
/// there were two editions.
public struct UpdateListed: Hashable, Sendable, Identifiable {
    public var version: String
    public var tag: String
    public var beta: Bool
    /// "2026-12-22"
    public var date: String?
    public var notes: String?
    public var id: String { version }

    public init?(_ j: JSON) {
        guard let o = j.object, o["draft"]?.bool != true, let tag = o["tag_name"]?.string, let m = tag.wholeMatch(of: /v?(\d+\.\d+\.\d+)(?:-(beta|stable))?/.ignoresCase()),
              o["assets"]?.array?.contains(where: { $0["name"]?.string == HarborEdition.swift.feed }) == true else { return nil }
        self.tag = tag
        version = String(m.1)
        beta = o["prerelease"]?.bool == true || m.2?.lowercased() == "beta"
        date = o["published_at"]?.string.flatMap { $0.firstMatch(of: /^\d{4}-\d{2}-\d{2}/).map { String($0.0) } }
        notes = o["body"]?.string?.nilIfBlank
    }
}

/// Which releases a Mac is offered (channel.ts), kept as the released app keeps it.
public enum UpdateChannel {
    public static let key = "harbor.update.channel.v1"
    public static func beta(_ store: any Store) -> Bool? {
        let normal = store.string(key).flatMap { try? JSON(parsing: $0) }?["normal"]?.string
        return normal == "beta" ? true : normal == "stable" ? false : nil
    }
    public static func set(_ beta: Bool, in store: any Store) {
        let c: JSON = beta ? "beta" : "stable"
        store.set(JSON.object(["channel": c, "normal": c]).serialized, for: key)
    }
}

/// "1.0.53", compared by its numbers. What follows a dash or plus is not looked at.
public struct UpdateVersion: Comparable, Sendable {
    let parts: [Int]

    public init?(_ text: String) {
        let parts = text.split(whereSeparator: { "-+".contains($0) }).first?.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) } ?? []
        guard parts.count == 3, parts.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        self.parts = parts.compactMap { $0 }
    }

    public static func < (a: Self, b: Self) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
}

public enum UpdateFailure: Error, Equatable, Sendable {
    /// The feed or the archive could not be fetched.
    case offline
    /// The archive isn't what the key's owner made, or not the release it was said to be.
    case notGenuine
    /// The app can't be changed where it is: a disk image, or a folder that is someone else's.
    case place
    /// It needs a newer macOS than this Mac has.
    case system(String)
    case install(String)
    /// The other edition is still at this version, older than the one that runs.
    case older(String)
}

/// Asks the feed.
public struct UpdateFeed: Sendable {
    private let source: UpdateSource
    private let http: any HTTPClient

    public init(_ source: UpdateSource, http: any HTTPClient = URLSessionHTTP()) { self.source = source; self.http = http }

    /// The feed's release when it is newer than `current`; with `beta`, the newest of all there are.
    public func newer(than current: String, beta: Bool = false) async throws -> UpdateRelease? {
        guard let mine = UpdateVersion(current) else { return nil }
        if beta, source.list != nil {
            guard let top = try await listed().first, let theirs = UpdateVersion(top.version), mine < theirs else { return nil }
            return try await release(top)
        }
        let release = try await read(source.feed)
        guard let theirs = UpdateVersion(release.version), mine < theirs else { return nil }
        return release
    }

    /// The React edition's newest release. One older than `current` is refused.
    public func other(than current: String) async throws -> UpdateRelease {
        guard let feed = source.other, let mine = UpdateVersion(current) else { throw UpdateFailure.offline }
        let release = try await read(feed)
        guard let theirs = UpdateVersion(release.version), mine <= theirs else { throw UpdateFailure.older(release.version) }
        return release
    }

    private func read(_ feed: URL) async throws -> UpdateRelease {
        let json = try await ask(feed)
        guard let release = UpdateRelease(json: json, secure: feed.scheme == "https") else { throw UpdateFailure.offline }
        return release
    }

    private func ask(_ url: URL) async throws -> JSON {
        let answer: HTTPResponse
        do { answer = try await http.send(HTTPRequest("GET", url.absoluteString, headers: ["Accept": "application/json", "Cache-Control": "no-cache"])) } catch { throw UpdateFailure.offline }
        guard answer.status == 200, let json = answer.json else { throw UpdateFailure.offline }
        return json
    }

    /// Every version there is, the newest first (github-releases.ts).
    public func listed() async throws -> [UpdateListed] {
        guard let list = source.list else { return [] }
        guard let all = try await ask(list).array else { throw UpdateFailure.offline }
        var seen = Set<String>()
        return all.compactMap(UpdateListed.init).filter { seen.insert($0.version).inserted }.stableSorted { UpdateVersion($0.version)! > UpdateVersion($1.version)! }
    }

    /// One of them, with what it has to install. Without an archive where it came before those.
    public func release(_ l: UpdateListed) async throws -> UpdateRelease {
        guard let downloads = source.downloads else { throw UpdateFailure.offline }
        do {
            let r = try await read(downloads.appending(path: l.tag).appending(path: HarborEdition.swift.feed))
            guard r.version == l.version else { throw UpdateFailure.notGenuine }
            return r
        } catch UpdateFailure.offline { return UpdateRelease(version: l.version, notes: l.notes, archive: nil) }
    }
}
