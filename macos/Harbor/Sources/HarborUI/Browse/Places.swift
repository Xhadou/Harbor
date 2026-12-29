import HarborKit
import SwiftUI

/// A place's mark. No system symbol draws Anime's: it is "designed by Three musketeers from Flaticon",
/// credited in Settings, Licenses and in the README, and not under Harbor's licence.
struct PlaceIcon: View {
    let place: Place
    var size: CGFloat = 18

    var body: some View {
        if place == .anime {
            if let face = BundledArt.image("anime-flaticon.png") {
                Image(nsImage: face).resizable().interpolation(.high).renderingMode(.template).frame(width: size, height: size)
            }
        } else {
            Image(systemName: place.symbol)
        }
    }
}
