import HarborKit
import SwiftUI

struct FeedPage: View {
    let place: Place
    var body: some View { SoonPage(name: place.title) }
}
