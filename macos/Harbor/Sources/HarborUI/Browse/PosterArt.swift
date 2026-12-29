import HarborKit
import SwiftUI

/// Posters in the language Settings ask artwork in, one question a title, kept while the profile is in use.
@MainActor
final class LocalArt {
    private let browsing: Browsing
    /// A title without one has nil here.
    private(set) var known: [String: String?] = [:]
    private var asking: [String: Task<String?, Never>] = [:]

    private let local: Bool
    private let service: PosterService?
    private let imdb: (TitleRef) async -> String?

    init(_ browsing: Browsing, local: Bool = true, service: PosterService? = nil, imdb: @escaping (TitleRef) async -> String? = { _ in nil }) {
        self.browsing = browsing; self.local = local; self.service = service; self.imdb = imdb
    }

    private func served(_ t: TitleRef) async -> String? {
        guard let service else { return nil }
        var ids = PosterService.Ids(t.id, series: !t.isMovie)
        if service.needsImdb(ids), ids.tmdb != nil, let i = await imdb(t), i.hasPrefix("tt") { ids.imdb = i }
        guard let url = service.poster(ids) else { return nil }
        // A service without this title leaves it its own poster.
        return await ImageCache.shared.image(url, pixels: ImageCache.bucket(400)) == nil ? nil : url
    }

    static func covers(_ id: String) -> Bool { id.hasPrefix("tt") || id.hasPrefix("tmdb:") }

    func poster(_ t: TitleRef) async -> String? {
        if let k = known[t.id] { return k }
        if let same = asking[t.id] { return await same.value }
        let task = Task<String?, Never> { [browsing, local] in
            if let s = await served(t) { return s }
            return local ? await browsing.poster(of: t.id, type: t.type) : nil
        }
        asking[t.id] = task
        let found = await task.value
        asking[t.id] = nil
        known[t.id] = .some(found)
        return found
    }
}
