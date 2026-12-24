import HarborKit
import SwiftUI

/// Why a page has nothing, and the way out of it.
struct ListFailure: View {
    let why: BrowseFailure
    let again: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        switch why {
        case .noKey:
            Nothing(symbol: "key", title: tr("This page needs a TMDB key"), text: tr("It is free. Add one in Settings."), action: app.canOpenSettings ? tr("Open Settings") : nil) { app.openSettings(page: "advanced", tab: "metadata") }
        case .refused(401): Nothing(symbol: "key.slash", title: tr("TMDB didn't accept the key"), text: tr("Check it in Settings."), action: tr("Try again"), go: again)
        default: Nothing(symbol: "wifi.exclamationmark", title: tr("Couldn't load this page"), text: tr("Check your connection and try again."), action: tr("Try again"), go: again)
        }
    }
}
