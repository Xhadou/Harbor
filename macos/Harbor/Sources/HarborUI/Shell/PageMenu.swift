import HarborKit
import SwiftUI

/// The menu of a page's empty space (context-page-navigation.tsx): what is on the page has its own.
struct PageMenu: View {
    let model: AppModel

    var body: some View {
        Button(tr("common.back"), systemImage: "arrow.left") { model.goBack() }.disabled(!model.canGoBack)
        Button(tr("Refresh"), systemImage: "arrow.clockwise") { model.refreshHome() }
        PanelRule()
        let last = model.home.continueWatching.first
        Button(tr("Resume last watched"), systemImage: "play") { if let last { model.resume(last) } }.disabled(last == nil)
        PanelRule()
        PanelMenu(tr("Go to"), systemImage: "location") {
            ForEach(model.places) { p in
                Button { model.goTo(p) } label: { SpokenLabel(title: p.title, shown: Label { Text(p.title) } icon: { PlaceIcon(place: p) }) }
            }
        }
        if model.extras.social.hasPage, let mine = model.extras.social.handle {
            Button(tr("Open my profile"), systemImage: "person.crop.circle") { model.open(.profile(mine), from: nil) }
        }
    }
}
