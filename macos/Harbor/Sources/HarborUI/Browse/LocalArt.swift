import HarborKit
import SwiftUI

/// Posters in the language Settings ask artwork in, one question a title, kept while the profile is in use.
@MainActor
final class LocalArt {
    private let browsing: Browsing
    /// A title without one has nil here.
    private(set) var known: [String: String?] = [:]
    private var asking: [String: Task<String?, Never>] = [:]

    init(_ browsing: Browsing) { self.browsing = browsing }

    static func covers(_ id: String) -> Bool { id.hasPrefix("tt") || id.hasPrefix("tmdb:") }

    func poster(_ t: TitleRef) async -> String? {
        if let k = known[t.id] { return k }
        if let same = asking[t.id] { return await same.value }
        let task = Task { [browsing] in await browsing.poster(of: t.id, type: t.type) }
        asking[t.id] = task
        let found = await task.value
        asking[t.id] = nil
        known[t.id] = .some(found)
        return found
    }
}

extension EnvironmentValues {
    @Entry var localArt: LocalArt?
}

/// A title's poster on its card. With another artwork language than the usual, the frame waits
/// for that one: the English one would show first and be swapped.
struct PosterPicture: View {
    let title: TitleRef
    let width: CGFloat
    let height: CGFloat
    @Environment(\.localArt) private var local

    var body: some View {
        if let local, LocalArt.covers(title.id) {
            LocalPoster(title: title, width: width, height: height, art: local)
        } else { CardPicture(title.poster, width: width, height: height) }
    }
}

private struct LocalPoster: View {
    let title: TitleRef
    let width: CGFloat
    let height: CGFloat
    let art: LocalArt
    @State private var url: String?
    @State private var asked: String?

    var body: some View {
        let known = art.known[title.id]
        CardPicture(known.map { $0 ?? title.poster } ?? (asked == title.id ? url ?? title.poster : nil), width: width, height: height)
            .task(id: title.id) {
                guard art.known[title.id] == nil else { return }
                let found = await art.poster(title)
                guard !Task.isCancelled else { return }
                url = found
                asked = title.id
            }
    }
}
