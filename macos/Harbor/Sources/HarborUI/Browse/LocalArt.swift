import HarborKit
import SwiftUI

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
    @Environment(\.cardLook) private var look

    var body: some View {
        if let local, LocalArt.covers(title.id) {
            LocalPoster(title: title, width: width, height: height, art: local)
        } else { CardPicture(look.quality.address(title.poster), width: width * look.quality.share, height: height * look.quality.share, says: true) }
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
        CardPicture(known.map { $0 ?? title.poster } ?? (asked == title.id ? url ?? title.poster : nil), width: width, height: height, says: true)
            .task(id: title.id) {
                guard art.known[title.id] == nil else { return }
                let found = await art.poster(title)
                guard !Task.isCancelled else { return }
                url = found
                asked = title.id
            }
    }
}
