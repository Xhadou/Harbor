import HarborKit
import SwiftUI

struct AddonCollectionPage: View {
    let title: TitleRef
    var body: some View { SoonPage(name: title.name) }
}
