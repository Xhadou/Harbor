import HarborKit
import SwiftUI

/// "My List" at the top of a card's lists.
struct MyListChoice: View {
    let model: AppModel
    let title: TitleRef

    var body: some View {
        let later = model.extras.later, there = later.has(title)
        PanelChoice(tr("My List"), on: there) { later.put(title, !there) }
    }
}
