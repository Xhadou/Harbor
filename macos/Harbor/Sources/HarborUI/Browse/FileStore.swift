import Foundation
import HarborKit

/// What is worth keeping between launches but can be fetched again: a file for each key, in the
/// caches folder. `kept`: it can't be, and macOS may not throw it away.
final class FileStore: Store {
    private let folder: URL

    init(_ name: String, kept: Bool = false) {
        folder = (kept ? AppPaths.support : AppPaths.caches).appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func file(_ key: String) -> URL {
        folder.appendingPathComponent(key.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_"))) ?? "key")
    }

    func string(_ key: String) -> String? { try? String(contentsOf: file(key), encoding: .utf8) }
    func set(_ value: String, for key: String) { try? Data(value.utf8).write(to: file(key), options: .atomic) }
    func remove(_ key: String) { try? FileManager.default.removeItem(at: file(key)) }
    var keys: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).compactMap(\.removingPercentEncoding)
    }
}

/// For trying the app against a stand-in for TMDB: `HARBOR_DEV_TMDB_URL` takes the place of its
/// address and of its pictures', and `HARBOR_DEV_TMDB_KEY` is the key of a profile that has none.
/// Neither is set in a released app.
enum DevTmdb {
    private static let base = HarborEnvironment.current["HARBOR_DEV_TMDB_URL"].flatMap { $0.isEmpty ? nil : $0 }

    static func address(_ url: String) -> String {
        guard let base else { return url }
        for host in ["https://api.themoviedb.org", "https://image.tmdb.org"] where url.hasPrefix(host) { return base + url.dropFirst(host.count) }
        return url
    }

    struct Client: HTTPClient {
        let real = URLSessionHTTP()
        let outside = OutsideHTTP(HarborEnvironment.current)
        /// `HARBOR_DEV_ELSEWHERE`: AniList, MDBList and the rest are the stand-in's as well.
        static let all = HarborEnvironment.current["HARBOR_DEV_ELSEWHERE"] != nil
        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            // A tracker's list goes with the profile's sign-in: to the stand-in for those, if there is one.
            if request.headers["Authorization"] != nil || Self.all, !request.url.hasPrefix("https://api.themoviedb.org") { return try await outside.send(request) }
            var r = request
            r.url = DevTmdb.address(r.url)
            return try await real.send(r)
        }
    }

    static var http: HTTPClient { base == nil ? URLSessionHTTP() : Client() }
}
