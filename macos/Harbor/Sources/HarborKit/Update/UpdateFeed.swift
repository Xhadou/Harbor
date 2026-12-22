import Foundation

/// Where this build's updates come from and whose signature they need.
public struct UpdateSource: Sendable {
    public var feed: URL
    public var key: String

    /// The released app's (tauri.macos.conf.json): the same file, checked against the same key.
    public static let released = UpdateSource(
        feed: URL(string: "https://github.com/Xhadou/Harbor/releases/latest/download/latest.json")!,
        key: "dW50cnVzdGVkIGNvbW1lbnQ6IG1pbmlzaWduIHB1YmxpYyBrZXk6IDhGQjkzOTBBMjYxNUQ2OTUKUldTVjFoVW1Dam01ajJHVWZsMEVTdEQwbDZRY25MTzBtYXFnM056MHhCZi9KdVFXd3FOVS8vQkkK")

    public init(feed: URL, key: String) { self.feed = feed; self.key = key }

    /// Nil for a build that is not the released one: an update would put the release in its place.
    /// A build packaged with a feed and key of its own (package-app.sh) follows those.
    public init?(bundleId: String?, info: [String: Any]) {
        if let feed = (info["HarborUpdateFeed"] as? String).flatMap(URL.init(string:)), let key = info["HarborUpdateKey"] as? String {
            self.init(feed: feed, key: key)
        } else if bundleId == "app.harbor.mac" {
            self = .released
        } else { return nil }
    }
}

/// One release as `latest.json` tells it.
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
}

/// Asks the feed.
public struct UpdateFeed: Sendable {
    private let source: UpdateSource
    private let http: any HTTPClient

    public init(_ source: UpdateSource, http: any HTTPClient = URLSessionHTTP()) { self.source = source; self.http = http }

    /// The feed's release when it is newer than `current`.
    public func newer(than current: String) async throws -> UpdateRelease? {
        let answer: HTTPResponse
        do { answer = try await http.send(HTTPRequest("GET", source.feed.absoluteString, headers: ["Accept": "application/json", "Cache-Control": "no-cache"])) } catch { throw UpdateFailure.offline }
        guard answer.status == 200, let json = answer.json, let release = UpdateRelease(json: json, secure: source.feed.scheme == "https"),
              let theirs = UpdateVersion(release.version) else { throw UpdateFailure.offline }
        guard let mine = UpdateVersion(current), mine < theirs else { return nil }
        return release
    }
}
