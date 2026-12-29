import Foundation

/// What a .nfo says of a film or a show (sidecars.ts parseNfo).
struct FileNotes: Hashable, Sendable {
    var title: String?
    var showTitle: String?
    var year: Int?
    var rating: Double?
    var runtime: Double?
    var genres: [String]?
    var tmdbId: Int?
    var imdbId: String?
    var art = LocalFile.Art()

    init() {}

    #if os(macOS)
    /// Nothing of a file that isn't whole. What it points to elsewhere is never fetched.
    init(_ data: Data) {
        guard let doc = try? XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever]) else { return }
        func all(_ path: String) -> [XMLElement] { ((try? doc.nodes(forXPath: path)) ?? []).compactMap { $0 as? XMLElement } }
        func said(_ e: XMLElement?) -> String? { e?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank }
        func text(_ name: String) -> String? { said(all("//\(name)").first) }

        title = text("title") ?? text("originaltitle")
        showTitle = text("showtitle")
        year = (text("year") ?? (text("premiered") ?? text("aired") ?? text("releasedate")).map { String($0.prefix(4)) }).flatMap(Self.number)
        // `ratings` holds one for each site, with the number in `value`.
        rating = (all("//rating").first { $0.elements(forName: "value").isEmpty }.flatMap(said) ?? said(all("//ratings//rating//value").first))
            .flatMap { Double($0.prefix { $0.isNumber || $0 == "." }) }.flatMap { $0 > 0 ? $0 : nil }
        runtime = text("runtime").flatMap { Double($0.filter(\.isNumber)) }.flatMap { $0 > 0 ? $0 : nil }
        let named = all("//genre").compactMap(said).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        genres = named.isEmpty ? nil : named

        var ids: [String: String] = [:]
        for e in all("//uniqueid") { if let type = e.attribute(forName: "type")?.stringValue?.lowercased(), let v = said(e) { ids[type] = v } }
        let old = text("id")
        tmdbId = (ids["tmdb"] ?? text("tmdbid") ?? old.flatMap { $0.allSatisfy(\.isNumber) ? $0 : nil }).flatMap(Self.number)
        imdbId = (ids["imdb"] ?? text("imdbid") ?? old).flatMap { $0.hasPrefix("tt") ? $0 : nil }

        let thumbs = all("//thumb")
        func thumb(_ aspect: String) -> XMLElement? { thumbs.first { $0.attribute(forName: "aspect")?.stringValue == aspect && $0.attribute(forName: "season")?.stringValue.map(\.isEmpty) ?? true } }
        art = .init(poster: said(thumb("poster")), logo: said(thumb("clearlogo") ?? thumb("logo") ?? thumb("clearart")), backdrop: said(all("//fanart//thumb").first) ?? said(thumb("landscape")))
    }
    #else
    /// The phone has no folders of films to scan, and no XMLDocument to read one with.
    init(_ data: Data) {}
    #endif

    private static func number(_ s: String) -> Int? { Int(s.prefix { $0.isNumber }) }
}

/// The names in the folders a scan goes through, each read once.
final class Beside {
    private var names: [String: [String: String]] = [:]

    func first(_ wanted: [String], in folders: [String]) -> String? {
        for folder in folders {
            let here = names[folder] ?? Dictionary(((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).map { ($0.lowercased(), $0) }) { $1 }
            names[folder] = here
            if let hit = wanted.lazy.compactMap({ here[$0.lowercased()] }).first { return (folder as NSString).appendingPathComponent(hit) }
        }
        return nil
    }

    static func parts(_ path: String) -> (folder: String, stem: String) {
        let p = path as NSString
        return (p.deletingLastPathComponent, (p.lastPathComponent as NSString).deletingPathExtension)
    }

    func notes(of path: String) -> String? {
        let (folder, stem) = Self.parts(path)
        return first(["\(stem).nfo", "movie.nfo", "tvshow.nfo"], in: [folder])
    }

    func showNotes(of path: String) -> String? { first(["tvshow.nfo"], in: upward(path)) }

    private func upward(_ path: String) -> [String] {
        let folder = Self.parts(path).folder, parent = (folder as NSString).deletingLastPathComponent
        return parent.isEmpty || parent == folder ? [folder] : [folder, parent]
    }

    func art(of path: String) -> LocalFile.Art {
        let (folder, stem) = Self.parts(path)
        return .init(poster: first(["\(stem)-poster.jpg", "\(stem)-poster.png", "poster.jpg", "poster.png", "folder.jpg", "cover.jpg"], in: [folder]),
                     logo: first(["\(stem)-clearlogo.png", "\(stem)-logo.png", "clearlogo.png", "logo.png"], in: [folder]),
                     backdrop: first(["\(stem)-fanart.jpg", "\(stem)-fanart.png", "fanart.jpg", "fanart.png", "backdrop.jpg"], in: [folder]))
    }

    func showArt(of path: String, season: Int?) -> LocalFile.Art {
        let folders = upward(path), ofSeason = season.map { String(format: "season%02d-poster", $0) }.map { ["\($0).jpg", "\($0).png"] } ?? []
        return .init(poster: first(["poster.jpg", "poster.png", "folder.jpg", "cover.jpg"] + ofSeason, in: folders),
                     logo: first(["clearlogo.png", "logo.png"], in: folders), backdrop: first(["fanart.jpg", "fanart.png", "backdrop.jpg"], in: folders))
    }

    /// Nothing real is larger; a film given a wrong ending isn't read whole.
    func read(_ path: String?) -> FileNotes? {
        guard let path, let size = try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int, size < 4 << 20,
              let data = FileManager.default.contents(atPath: path) else { return nil }
        return FileNotes(data)
    }
}
