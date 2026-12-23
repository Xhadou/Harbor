import CryptoKit
import Foundation

/// The repositories and plugins on this Mac, in a folder of the app's own. Like in the released app
/// they stay on the computer: nothing of them goes into the account.
public struct PluginShelf: Sendable {
    private struct Book: Codable { var repos: [PluginRepo] = [], plugins: [InstalledPlugin] = [] }

    private let folder: URL
    public init(folder: URL) { self.folder = folder }

    private var book: URL { folder.appendingPathComponent("plugins.json") }
    private func code(_ hash: String) -> URL { folder.appendingPathComponent("\(hash).js") }

    public static func hash(_ code: String) -> String { SHA256.hash(data: Data(code.utf8)).map { String(format: "%02x", $0) }.joined() }

    /// A plugin whose file isn't what was installed is marked and doesn't run.
    public func read() -> (repos: [PluginRepo], plugins: [InstalledPlugin]) {
        guard let data = try? Data(contentsOf: book), var b = try? JSONDecoder().decode(Book.self, from: data) else { return ([], []) }
        for i in b.plugins.indices { b.plugins[i].filesChanged = source(b.plugins[i].hash) == nil }
        return (b.repos, b.plugins)
    }

    /// Keeps the code of `plugins` and what they had before; other code goes.
    public func write(_ repos: [PluginRepo], _ plugins: [InstalledPlugin]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(Book(repos: repos, plugins: plugins)).write(to: book, options: .atomic)
        let kept = Set(plugins.flatMap { [$0.hash, $0.previous?.hash].compactMap { $0.map { "\($0).js" } } })
        for file in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where file.hasSuffix(".js") && !kept.contains(file) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
    }

    public func keep(_ code: String) throws -> String {
        let hash = Self.hash(code)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(code.utf8).write(to: self.code(hash), options: .atomic)
        return hash
    }

    /// Nil when it is gone or was changed.
    public func source(_ hash: String) -> String? {
        guard hash.wholeMatch(of: /[0-9a-f]{64}/) != nil, let data = try? Data(contentsOf: code(hash)), let text = String(data: data, encoding: .utf8), Self.hash(text) == hash else { return nil }
        return text
    }
}

/// Fetching what a repository lists (repos.ts, install.ts). It installs nothing by itself.
extension FencedHTTP {
    static let largest = 2 * 1024 * 1024

    private func fetch(_ url: String, most: Int = FencedHTTP.largest, _ code: PluginError.Code) async throws -> Answer {
        let a: Answer
        do { a = try await send(url, headers: ["User-Agent": "Harbor"], most: most, timeout: .seconds(20)) } catch let e as CancellationError { throw e } catch let e as Failure where e == Self.tooLarge { throw PluginError(.tooLarge) } catch { throw PluginError(code) }
        if !a.ok { throw PluginError(code, "HTTP \(a.status)") }
        return a
    }

    public func repo(_ url: String) async throws -> PluginRepo {
        let a = try await fetch(url, .noAnswer)
        guard let json = try? JSON(parsing: Self.text(a.body)) else { throw PluginError(.notARepo) }
        var repo = try PluginRepo.read(json, at: url)
        repo.checkedAt = Date()
        return repo
    }

    /// The repository behind a pasted link, wherever its manifest lies.
    public func add(_ raw: String, known: [PluginRepo]) async throws -> PluginRepo {
        let places = PluginRepo.candidates(try PluginRepo.address(raw))
        if known.contains(where: { places.contains($0.url) }) { throw PluginError(.alreadyAdded) }
        var last: Error = PluginError(.noAnswer)
        for url in places {
            do {
                let r = try await repo(url)
                if !r.entries.isEmpty || url == places.last { return r }
            } catch let e as CancellationError { throw e } catch { last = error }
        }
        throw last
    }

    /// The plugin to ask what an untyped repository is for; nil when it says so itself.
    public func firstToAsk(_ repo: PluginRepo) -> PluginEntry?? { repo.untyped && !repo.script ? .some(repo.entries.first) : .none }

    public func code(_ entry: PluginEntry) async throws -> String {
        let text = Self.text(try await fetch(entry.entry, .fetchFailed).body)
        if let sum = entry.sha256, sum != PluginShelf.hash(text) { throw PluginError(.checksum) }
        return text
    }

    public func icon(_ url: String) async -> Data? {
        guard let a = try? await send(url, most: 512 * 1024, timeout: .seconds(8)), a.ok, a.headers["content-type"]?.hasPrefix("image/") == true else { return nil }
        return a.body
    }
}
