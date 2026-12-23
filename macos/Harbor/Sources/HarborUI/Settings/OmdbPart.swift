import HarborKit
import SwiftUI

/// Settings › Advanced › Metadata: what is left of OMDb's day (providers-tab.tsx `OmdbBudgetRow`).
struct OmdbBudgetPart: View {
    let model: AppModel
    @State private var budget = OmdbBudget.shared.state
    @State private var done = false

    var body: some View {
        SettingLines {
            SettingLine(id: "omdb.budget", title: tr("OMDB daily budget"), desc: words, press: key ? { reset() } : nil) {
                if key {
                    Button(done ? tr("Reset") : tr("Reset counter"), systemImage: done ? "checkmark" : "arrow.clockwise") { reset() }
                        .buttonStyle(.setting).contentTransition(.opacity)
                }
            }
        }
        .task {
            while !Task.isCancelled { budget = OmdbBudget.shared.state; try? await Task.sleep(for: .seconds(2)) }
        }
    }

    private var key: Bool { model.browse?.omdbKey?.isEmpty == false }

    private var words: String {
        guard key else { return tr("Save an OMDB key in Library & metadata to enable rating fetches.") }
        if budget.keyInvalid { return tr("Key rejected. Check it on Library & metadata.") }
        return tr("{used} / {limit} requests today.", ["used": budget.used, "limit": budget.limit]) + (budget.exhausted ? " " + tr("Budget exhausted, resets at midnight UTC.") : "")
    }

    private func reset() {
        OmdbBudget.shared.reset()
        withAnimation(Motion.quick) { budget = OmdbBudget.shared.state; done = true }
        Task { try? await Task.sleep(for: .seconds(1.4)); withAnimation(Motion.quick) { done = false } }
    }
}
