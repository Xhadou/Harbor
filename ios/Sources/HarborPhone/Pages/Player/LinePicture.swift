import HarborKit
import HarborPlayer
import SwiftUI

/// The film where the finger is, over the line. Until that picture is there the nearest one stands in, out of
/// focus where it is another scene's, and before there is any the title's own: it is never empty.
struct LinePicture: View {
    static let size = CGSize(width: 196, height: 110)
    let model: PlayerModel
    let at: Double

    var body: some View {
        let found = model.seekPictures.picture(near: at)
        ZStack {
            Color.black
            Art(url: model.request.title.backdrop, or: model.request.title.poster, side: Self.size.width).opacity(0.6)
            if let found {
                Color.clear.overlay { Image(decorative: found.image, scale: 1).resizable().scaledToFill() }.clipped()
                    .blur(radius: found.far ? 3 : 0, opaque: true)
                    .animation(.easeOut(duration: 0.25), value: found.far)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: found == nil)
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(.rect(cornerRadius: 14))
        .shadow(color: .black.opacity(0.5), radius: 14, y: 5)
        .accessibilityHidden(true)
    }
}
