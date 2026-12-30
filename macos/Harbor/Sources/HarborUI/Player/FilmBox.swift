import SwiftUI

/// A picture of the film over the timeline, on either app: it fills its box whatever its shape. Until there is any,
/// `behind` stands there. Both only lie over the box, so neither can stretch it or move the other, and nothing is
/// blurred: the Mac draws a picture that is wider than its place too low with a blur on it.
struct FilmBox<Behind: View>: View {
    let image: CGImage?
    let size: CGSize, corner: CGFloat
    @ViewBuilder let behind: Behind

    var body: some View {
        Color.black.frame(width: size.width, height: size.height)
            .overlay { behind.frame(width: size.width, height: size.height).opacity(0.6) }
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                        .frame(width: size.width, height: size.height).clipped()
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: image == nil)
            .clipShape(.rect(cornerRadius: corner))
    }
}
