import Foundation

/// What a profile's TorBox account has finished downloading (lib/debrid/torbox-cloud.ts).
public struct TorBoxCloud: Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case torrents, usenet, webdl
        fileprivate var parameter: String { switch self { case .torrents: "torrent_id"; case .usenet: "usenet_id"; case .webdl: "web_id" } }
    }

    public struct File: Hashable, Sendable, Identifiable {
        public var id: Int
        public var name: String
        public var size: Int
        /// The name without the folders before it.
        public var short: String { name.split(separator: "/").last.map(String.init) ?? name }
    }

    public struct Item: Hashable, Sendable, Identifiable {
        public var kind: Kind
        public var number: Int
        public var name: String
        public var videos: [File]
        public var id: String { "\(kind.rawValue):\(number)" }
    }

    public enum Failure: Error, Hashable, Sendable { case key, unreachable }

    private static let base = "https://api.torbox.app/v1/api"
    private static let films: Set<String> = ["mkv", "mp4", "avi", "mov", "webm", "m4v", "ts", "m2ts", "wmv", "flv", "mpg", "mpeg", "ogv", "3gp"]
    private let key: String
    private let http: HTTPClient

    public init(key: String, http: HTTPClient) { self.key = key; self.http = http }

    private func ask(_ path: String) async throws -> JSON {
        let r: HTTPResponse
        do { r = try await http.send(HTTPRequest("GET", Self.base + path, headers: ["Authorization": "Bearer \(key)", "Accept": "application/json"])) } catch is CancellationError { throw CancellationError() } catch { throw Failure.unreachable }
        if r.status == 401 || r.status == 403 { throw Failure.key }
        guard r.ok, let j = r.json, j["success"].looseBool == true else { throw Failure.unreachable }
        return j["data"] ?? .null
    }

    /// The finished downloads with a video among their files. Throws only when none of the three lists answered.
    public func items() async throws -> [Item] {
        var out: [Item] = [], failure: Error?, answered = false
        for kind in Kind.allCases {
            do {
                var from = 0
                while true {
                    let page = try await ask("/\(kind.rawValue)/mylist?offset=\(from)&limit=1000").array ?? []
                    out += page.compactMap { Self.item($0, kind) }
                    from += 1000
                    if page.count < 1000 { break }
                }
                answered = true
            } catch is CancellationError { throw CancellationError() } catch { failure = error }
        }
        if !answered, let failure { throw failure }
        return out
    }

    private static func item(_ j: JSON, _ kind: Kind) -> Item? {
        guard let o = j.object, let id = o.int("id"), o.bool("download_finished") == true || o.bool("download_present") == true else { return nil }
        let videos = (o.array("files") ?? []).compactMap { f -> File? in
            guard let id = f["id"].looseInt, let name = f["name"].content ?? f["short_name"].content, films.contains(name.split(separator: ".").last?.lowercased() ?? "") else { return nil }
            return File(id: id, name: name, size: f["size"].looseInt ?? 0)
        }
        return videos.isEmpty ? nil : Item(kind: kind, number: id, name: o.content("name") ?? "TorBox \(id)", videos: videos.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
    }

    /// Where a file can be played from, for a while.
    public func link(_ item: Item, _ file: File) async throws -> String {
        let link = try await ask("/\(item.kind.rawValue)/requestdl?token=\(key.queryEncoded)&\(item.kind.parameter)=\(item.number)&file_id=\(file.id)&zip_link=false").content ?? ""
        guard link.hasPrefix("https://") || link.hasPrefix("http://") else { throw Failure.unreachable }
        return link
    }
}
