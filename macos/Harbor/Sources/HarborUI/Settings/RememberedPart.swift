import HarborKit
import SwiftUI

/// What Harbor remembers of sources and of the shows to go on with, each to be forgotten.
struct RememberedPart: View {
    let model: AppModel
    @State private var cleared: String?
    @State private var turn = 0

    var body: some View {
        let _ = turn
        SettingLines {
            line("cache.sources", tr("Stream picker cache"), tr("Remembered source lists per title. Clears stale results after changing addons or debrid."), model.mind.shelf.count) { model.mind.shelf.clear() }
            line("cache.dead", tr("Dead stream marks"), tr("Sources Harbor flagged as broken. Clear to give them another chance."), model.deadSources.count) {
                model.deadSources.clearAll()
                model.failedSources.clear()
            }
            line("cache.continue", tr("Continue Watching suggestions cache"), tr("Resurface picks for the home rail. Rebuilds overnight."), model.keptShows.count) {
                model.keptShows = [:]
                model.refreshContinue()
            }
            ForEach(SettingsCatalog.liveCaches) { CatalogRow(model: model, row: $0) }
        }
        .animation(Motion.quick, value: cleared)
    }

    private func line(_ id: String, _ title: String, _ about: String, _ n: Int, _ clear: @escaping () -> Void) -> some View {
        let ask = {
            model.center.confirm(tr("Clear {name}", ["name": title]), about, tr("Clear")) {
                clear()
                turn += 1
                cleared = id
                Task { try? await Task.sleep(for: .seconds(2.2)); if cleared == id { cleared = nil } }
            }
        }
        return SettingLine(id: id, title: title, desc: about + "\n" + tr("{n} entries", ["n": n]), press: n == 0 ? nil : ask) {
            Button(action: ask) { Text(cleared == id ? tr("Cleared") : tr("Clear")).contentTransition(.opacity) }.buttonStyle(.setting).disabled(n == 0)
        }
    }
}
