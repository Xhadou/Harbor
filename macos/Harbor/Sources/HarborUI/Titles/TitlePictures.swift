import HarborKit
import Observation
import SwiftUI

/// The pictures a title's backdrop goes through, where the profile wants that.
@MainActor
@Observable
final class TitlePictures {
    private(set) var all: [String] = []
    private var at = 0

    var now: String? { all.count > 1 && all.indices.contains(at) ? all[at] : nil }

    func load(_ title: TitleRef, _ model: AppModel) async {
        guard model.flag("heroBackdropCarousel"), let b = model.browse, !b.isKid else { return }
        var id = title.id.hasPrefix("tmdb:") ? title.id : b.ids.tmdb(title.id)
        if id == nil, title.id.hasPrefix("tt"), b.hasKey { id = try? await b.browsing.title(imdb: title.id, type: title.type)?.meta.id }
        guard id != nil || b.fanart != nil, !Task.isCancelled else { return }
        var found: [String] = []
        if let id { found = await b.browsing.backdrops(tmdb: id) }
        if found.count < 8, let f = b.fanart, let art = await b.browsing.fanart(of: Meta(id: title.id, type: title.type, name: title.name), tmdb: id, from: f) {
            found += art.backdrops.prefix(8 - found.count)
        }
        guard !Task.isCancelled else { return }
        if let own = title.backdrop, found.count > 1 { found.removeAll { $0.split(separator: "/").last == own.split(separator: "/").last }; found.insert(own, at: 0) }
        all = found
    }

    /// The next one every so often (detail.tsx), while the page is looked at.
    func turn() async {
        while all.count > 1, (try? await Task.sleep(for: .seconds(9))) != nil {
            let next = (at + 1) % all.count
            _ = await ImageCache.shared.image(all[next], pixels: ImageCache.bucket(TitleView.backdropWidth * 2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 1.2)) { at = next }
        }
    }
}
