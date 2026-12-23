import AppKit
import HarborKit
import Observation
import SwiftUI

/// The prizes' own pictures on this Mac, for every profile.
@MainActor
@Observable
final class AwardIcons {
    private(set) var packs = AwardIconPacks()
    @ObservationIgnored private let drawn: LinkedPictures
    @ObservationIgnored private let file: URL
    @ObservationIgnored private let http: HTTPClient

    enum Failure: Error { case notAPack, refused(Int), nothingMatched }

    init(file: URL = AppPaths.support.appending(path: "award-icons.json"), http: HTTPClient) {
        self.file = file
        self.http = http
        drawn = LinkedPictures(http: http)
        packs = AwardIconPacks(try? String(contentsOf: file, encoding: .utf8))
        Task {
            let lists = BundledLists()
            let all = await lists.awards() + lists.animeAwards()
            marks = Dictionary(all.map { ($0.type, $0.logo) }) { a, _ in a }
        }
    }

    /// The app's own file for each prize.
    private var marks: [String: String] = [:]

    func logo(_ type: String) -> String? { marks[type.hasSuffix("_logo") ? String(type.dropLast(5)) : type] }

    func image(_ type: String) -> NSImage? { packs.icon(type).flatMap { drawn[$0] } }

    private func save(_ change: (inout AwardIconPacks) -> Void) {
        var next = packs
        change(&next)
        guard next != packs else { return }
        withAnimation(Motion.quick) { packs = next }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(next.text.utf8).write(to: file, options: .atomic)
    }

    func install(from address: String) async throws {
        let r = try await http.send(HTTPRequest("GET", address))
        guard r.ok else { throw Failure.refused(r.status) }
        guard let p = r.json.flatMap(AwardIconPacks.pack) else { throw Failure.notAPack }
        save { $0.install(p) }
    }

    /// Picture files or a .zip of them, each named after its award. How many were used and how many not.
    func install(files: [URL]) async throws -> (matched: Int, skipped: Int) {
        let zip = files.count == 1 && files[0].pathExtension.lowercased() == "zip" ? files[0] : nil
        let list: [(name: String, data: Data)] = await Task.detached {
            if let zip { return (try? Data(contentsOf: zip)).map { ZipFile.entries($0) } ?? [] }
            return files.compactMap { u in (try? Data(contentsOf: u)).map { (u.lastPathComponent, $0) } }
        }.value
        var icons: [String: String] = [:], skipped = 0
        for (name, data) in list {
            guard let url = Self.encoded(data, name: name, most: 96) else { continue }
            if let key = AwardIconPacks.award(file: name) { icons[key] = url } else { skipped += 1 }
        }
        guard !icons.isEmpty else { throw Failure.nothingMatched }
        let name = zip.map { $0.deletingPathExtension().lastPathComponent } ?? tr("My icons")
        save { $0.install(.init(name: name, author: zip == nil ? tr("Uploads") : tr("Imported"), icons: icons)) }
        return (icons.count, skipped)
    }

    func set(_ type: String, file: URL) {
        guard let d = try? Data(contentsOf: file), let url = Self.encoded(d, name: file.lastPathComponent, most: 128) else { return }
        save { $0.custom[type] = url }
    }

    func clear(_ type: String) { save { $0.custom[type] = nil } }
    func remove(_ pack: String) { save { $0.packs.removeAll { $0.name == pack } } }

    /// A picture as a data URL, no larger than it is ever drawn.
    static func encoded(_ data: Data, name: String, most: CGFloat) -> String? {
        if name.lowercased().hasSuffix(".svg") { return "data:image/svg+xml;base64,\(data.base64EncodedString())" }
        guard let png = Pictures.png(data, most: most) else { return nil }
        return "data:image/png;base64,\(png.base64EncodedString())"
    }
}

/// Pictures from links or data URLs, drawn once each. One from a link comes when it has loaded.
@MainActor
@Observable
final class LinkedPictures {
    private var images: [String: NSImage] = [:]
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private let http: HTTPClient

    init(http: HTTPClient) { self.http = http }

    subscript(from: String) -> NSImage? {
        if let i = images[from] { return i }
        guard asked.insert(from).inserted else { return nil }
        Task {
            var data = Self.inline(from)
            if data == nil, from.hasPrefix("http"), let r = try? await http.send(HTTPRequest("GET", from)), r.ok { data = r.body }
            if let i = data.flatMap(NSImage.init(data:)) { images[from] = i }
        }
        return nil
    }

    /// The bytes of a data URL.
    static func inline(_ url: String) -> Data? {
        guard url.hasPrefix("data:"), let comma = url.firstIndex(of: ",") else { return nil }
        let body = String(url[url.index(after: comma)...])
        return url[..<comma].hasSuffix(";base64") ? Data(base64Encoded: body, options: .ignoreUnknownCharacters) : body.removingPercentEncoding.map { Data($0.utf8) }
    }
}

enum Pictures {
    /// The picture as a PNG no longer than `most` pixels on its longer side.
    static func png(_ data: Data, most: CGFloat) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: most,
              ] as CFDictionary) else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}

extension EnvironmentValues {
    @Entry var awardIcons: AwardIcons?
}
