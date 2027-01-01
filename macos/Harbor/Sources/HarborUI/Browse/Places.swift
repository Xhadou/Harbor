import HarborKit
import SwiftUI

struct PlaceIcon: View {
    let place: Place
    var size: CGFloat = 18

    var body: some View {
        NavigationMark(place.rawValue, size: size, fallback: place.symbol)
    }
}
