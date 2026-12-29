import HarborKit
import SwiftUI

/// A profile's picture, or its letters on its colour.
struct Face: View {
    let profile: Profile
    var size: CGFloat = 96

    /// The one that is on this phone; one on the web is fetched as it is shown.
    static func picture(_ p: Profile) -> UIImage? {
        OwnPictures.shared.image(p.syncId) ?? p.avatar.flatMap { BundledAvatars.image($0) ?? LinkedPictures.inline($0).flatMap(UIImage.init(data:)) }
    }

    var body: some View {
        ZStack {
            Color(css: profile.color)
            if let image = Self.picture(profile) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let a = profile.avatar, a.hasPrefix("http") {
                Art(url: a, side: size)
            } else { Text(profile.name.prefix(1).uppercased()).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white) }
        }
        .frame(width: size, height: size).clipShape(.circle).accessibilityHidden(true)
    }
}
