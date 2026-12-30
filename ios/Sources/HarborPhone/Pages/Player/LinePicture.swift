import HarborKit
import HarborPlayer
import SwiftUI

/// The film where the finger is, over the line; the nearest picture there is until that one comes, and before
/// there is any the title's own: it is never empty.
struct LinePicture: View {
    static let size = CGSize(width: 196, height: 110)
    let model: PlayerModel
    let at: Double

    var body: some View {
        FilmBox(image: model.seekPictures.picture(near: at), size: Self.size, corner: 14) {
            Art(url: model.request.title.backdrop, or: model.request.title.poster, side: Self.size.width)
        }
        .shadow(color: .black.opacity(0.5), radius: 14, y: 5)
        .accessibilityHidden(true)
    }
}
