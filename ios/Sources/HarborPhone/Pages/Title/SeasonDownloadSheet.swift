import HarborKit
import SwiftUI

/// A season to save: each episode from its best source, or all of it out of one package where a service has one.
struct SeasonDownloadSheet: View {
    let request: SourcesRequest
    @Environment(AppModel.self) private var app
    @State private var season: SeasonDownload?

    private var name: String { request.season.first.map { tr("Season {n}", ["n": $0.season]) } ?? tr("this season") }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(request.title.name).font(.title2.bold())
                        Text("\(name) · \(episodeCount(request.season.count))").font(.subheadline).foregroundStyle(Theme.inkMuted)
                    }
                    MainButton(tr("Download this season"), symbol: "arrow.down") { go { $0.takeEach() } }
                }
                // Clear of the row's round corner, which cuts what is in it.
                .listRowInsets(EdgeInsets(top: 14, leading: 4, bottom: 8, trailing: 4))
            }
            .listRowBackground(Color.clear)
            if let packs = season?.packs, !packs.isEmpty {
                Section {
                    ForEach(Array(packs.enumerated()), id: \.offset) { _, s in row(s.parsed) }
                } header: {
                    Text(tr("Choose one season package. Harbor will match and download every available episode from it.")).font(.footnote).foregroundStyle(Theme.inkMuted).textCase(nil).padding(.bottom, 6)
                }
                .listRowBackground(Color.white.opacity(0.07))
            } else if season?.packs == nil {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text(tr("Searching sources…")).font(.footnote).foregroundStyle(Theme.inkMuted) }
                    .frame(maxWidth: .infinity).listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
        }
        .listStyle(.insetGrouped).scrollContentBackground(.hidden).contentMargins(.top, 0, for: .scrollContent)
        .task {
            let s = season ?? SeasonDownload(app: app, request: request)
            season = s
            if s.packs == nil { await s.load() }
        }
    }

    private func row(_ s: ParsedStream) -> some View {
        let facts = SourceDescription.facts(s)
        return Button { go { $0.take(s) } } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(facts.quality).font(.headline).foregroundStyle(Theme.ink)
                Text(TitleLine.joined(facts.facts + sourceNotes(s, app.extras.debrids) + [s.stream.addonName])).font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
        }
    }

    /// The sheet goes at once, and what comes of it is said over the page.
    private func go(_ begin: (SeasonDownload) -> Void) {
        let s = season ?? SeasonDownload(app: app, request: request), app = app
        begin(s)
        app.extras.downloads.feel()
        if let note = s.note { app.say(note, "arrow.down") } else { app.say(tr("Preparing download"), "arrow.down") }
        app.back()
        Task {
            for await busy in Observations({ s.each || s.working != nil }) where !busy { break }
            if let note = s.note { app.say(note, "arrow.down") }
        }
    }
}
