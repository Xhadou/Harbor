import HarborKit
import SwiftUI

struct SettingsSheet: View {
    let opening: Way.SettingsOpening
    @Environment(AppModel.self) private var app
    var body: some View {
        NavigationStack {
            List {
                Button(tr("Switch profile")) { Way.shared.settings = nil; app.switchProfile() }
                Button(tr("Sign out"), role: .destructive) { Way.shared.settings = nil; Task { await app.signOut() } }
            }.navigationTitle(tr("nav.settings"))
        }
    }
}
