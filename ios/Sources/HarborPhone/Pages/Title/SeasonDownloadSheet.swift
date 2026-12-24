import HarborKit
import SwiftUI

/// A season to save: each episode from its best source, or all of it out of one package where a service has one.
/// `tall`: what it needs, for the sheet to be no taller.
struct SeasonDownloadSheet: View {
    let request: SourcesRequest
    @Binding var tall: CGFloat
    @Environment(AppModel.self) private var app
    @State private var season: SeasonDownload?
    @State private var bar: CGFloat = 0
    @State private var content: CGFloat = 0

    private var name: String { request.season.first.map { tr("Season {n}", ["n": $0.season]) } ?? tr("this season") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(request.title.name).font(.title2.bold())
                    Text("\(name) · \(episodeCount(request.season.count))").font(.subheadline).foregroundStyle(Theme.inkMuted)
                }
                MainButton(tr("Download this season"), symbol: "arrow.down") { go { $0.takeEach() } }
                if let packs = season?.packs, !packs.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(tr("Choose one season package. Harbor will match and download every available episode from it.")).font(.footnote).foregroundStyle(Theme.inkMuted)
                        VStack(spacing: 0) {
                            ForEach(Array(packs.enumerated()), id: \.offset) { n, s in
                                if n > 0 { Divider().padding(.leading, 16) }
                                row(s.parsed)
                            }
                        }
                        .background(Theme.elevated, in: .rect(cornerRadius: 22))
                    }
                } else if season?.packs == nil {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text(tr("Searching sources…")).font(.footnote).foregroundStyle(Theme.inkMuted) }.frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Theme.inset).padding(.top, 8).padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { content = $0; tall = content + bar }
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { bar = $0; tall = content + bar }
        // Glass would let the page's white button shine through behind the words.
        .presentationBackground(Theme.surface)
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
            .multilineTextAlignment(.leading).padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// The sheet goes at once, and what comes of it is said over the page.
    private func go(_ begin: (SeasonDownload) -> Void) {
        let s = season ?? SeasonDownload(app: app, request: request), app = app, who = app.active?.syncId
        begin(s)
        app.extras.downloads.feel()
        if let note = s.note { app.say(note, "arrow.down") } else { app.say(tr("Preparing download"), "arrow.down") }
        app.back()
        Task {
            for await busy in Observations({ s.each || s.working != nil }) where !busy { break }
            if app.isStillIn(who), let note = s.note { app.say(note, "arrow.down") }
        }
    }
}
