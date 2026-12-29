import HarborKit
import Observation
import SwiftUI

/// Which of the lists on PublicMetaDB is shown, and whether titles go to it.
struct PublicMetaControls: View {
    let model: AppModel
    let sites: SiteLists
    let again: () -> Void

    var body: some View {
        PanelMenu {
            ForEach(sites.lists) { l in
                Toggle(name(l), isOn: Binding(get: { sites.list?.id == l.id }, set: { on in if on { sites.pick(l) { model.say(tr(PmdbFailure.read.words), "exclamationmark.triangle") } } }))
            }
        } label: { MenuPill(text: sites.list.map(\.name) ?? tr("Unavailable list"), on: false) }
            .buttonStyle(.plain).fixedSize()
            .disabled(sites.lists.isEmpty)
        if sites.list != nil {
            Button(sites.isUsual ? tr("Default list") : tr("Set as default"), systemImage: sites.isUsual ? "checkmark" : "pin") { sites.makeUsual() }
                .buttonStyle(PillButton(large: true)).disabled(sites.isUsual)
                .help(tr("\"Add to PMDB\" saves to your default list. Browsing another list does not change it."))
        }
        Button(action: again) { Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold)) }
            .buttonStyle(PillButton(large: true)).accessibilityLabel(tr("Refresh PublicMetaDB lists")).help(tr("Refresh PublicMetaDB lists"))
    }

    private func name(_ l: PmdbList) -> String {
        let usual = sites.usual.map { $0 == l.id } ?? l.isWatchlist
        return l.name + (usual ? " · " + tr("Default") : "")
    }
}
