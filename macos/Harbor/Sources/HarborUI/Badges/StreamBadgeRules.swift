import HarborKit
import SwiftUI

/// The badges of one's own on this Mac, for every profile.
@MainActor
@Observable
final class StreamBadgeDesk {
    private(set) var badges: StreamBadges
    @ObservationIgnored let pictures: LinkedPictures
    @ObservationIgnored private let file: URL
    @ObservationIgnored private let http: HTTPClient
    @ObservationIgnored private var compiled: [String: NSRegularExpression?] = [:]
    /// What matched, by the text it was matched against.
    @ObservationIgnored private var matched: [String: [StreamBadges.Rule]] = [:]

    enum Failure: Error { case refused(Int) }

    init(file: URL = AppPaths.support.appending(path: "stream-badges.json"), http: HTTPClient) {
        self.file = file
        self.http = http
        pictures = LinkedPictures(http: http)
        badges = StreamBadges(try? String(contentsOf: file, encoding: .utf8))
    }

    func change(_ edit: (inout StreamBadges) -> Void) {
        var next = badges
        edit(&next)
        guard next != badges else { return }
        matched = [:]
        withAnimation(Motion.quick) { badges = next }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(next.text.utf8).write(to: file, options: .atomic)
    }

    func rules(for text: String) -> [StreamBadges.Rule] {
        guard !badges.rules.isEmpty else { return [] }
        if let m = matched[text] { return m }
        let m = badges.matching(text) { p in
            if let c = compiled[p] { return c }
            let c = StreamBadges.expression(p)
            compiled[p] = .some(c)
            return c
        }
        matched[text] = m
        return m
    }

    func take(_ text: String) throws -> StreamBadges.Imported {
        var out = StreamBadges.Imported(), next = badges
        out = try next.take(text)
        change { $0 = next }
        return out
    }

    func take(from address: String) async throws -> StreamBadges.Imported {
        let r = try await http.send(HTTPRequest("GET", address))
        guard r.ok else { throw Failure.refused(r.status) }
        return try take(String(decoding: r.body, as: UTF8.self))
    }
}
