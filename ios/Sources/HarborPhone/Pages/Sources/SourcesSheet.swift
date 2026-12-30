import HarborKit
import SwiftUI

/// Where a video's sources are found and picked, half over the page it was asked from. While Play looks for one by
/// itself the sheet is low and only says so.
struct SourcesSheet: View {
    let request: SourcesRequest
    @Environment(AppModel.self) private var app
    @State private var finder: SourceFinder?
    @State private var height = PresentationDetent.medium
    /// What a season's sheet needs.
    @State private var tall: CGFloat = 260

    private static let low = PresentationDetent.height(230)
    private var heights: Set<PresentationDetent> { looks ? [Self.low] : request.season.isEmpty ? [.medium, .large] : [.height(tall)] }
    private var looks: Bool { request.auto != nil && (finder?.stage ?? .looking) == .looking }

    var body: some View {
        NavigationStack {
            Group {
                if !request.season.isEmpty { SeasonDownloadSheet(request: request, tall: $tall) } else if looks {
                    SourcesLooking(request: finder?.filled ?? request, desk: finder?.desk) { finder?.leaveToViewer() }.transition(.opacity)
                } else if let finder { SourceChoices(request: request, finder: finder, onPick: pick).transition(.opacity) }
            }
            .navigationTitle(looks ? "" : request.download ? tr("Download") : tr("Sources")).navigationBarTitleDisplayMode(.inline)
            .toolbar { if let finder, !looks, finder.stage == .list, !finder.state.all.isEmpty, request.season.isEmpty { ToolbarItem(placement: .topBarTrailing) { SourceFilterMenu(finder: finder) } } }
            .toolbarVisibility(looks ? .hidden : .visible, for: .navigationBar)
        }
        .presentationDetents(heights, selection: $height)
        .presentationDragIndicator(.visible)
        // Glass would let the page's white button shine through behind the words.
        .presentationBackground(Theme.surface)
        .onChange(of: heights, initial: true) { height = looks ? Self.low : request.season.isEmpty ? .medium : .height(tall) }
        .asks(Binding { app.desk.question } set: { app.desk.question = $0 })
        .task(id: finder?.turn) {
            guard request.season.isEmpty else { return }
            guard let finder else { finder = SourceFinder(request); return }
            await finder.search(app) { pick, others in
                app.play(pick, for: finder.filled, meta: finder.meta, others: others, standsIn: finder.desk.standsIn)
                app.dropSources()
            }
        }
    }

    private func pick(_ s: ScoredStream) {
        guard let finder else { return }
        if request.download { if finder.saves(s, app) { app.back() } } else { app.play(s, for: finder.filled, meta: finder.meta) }
    }
}

/// Play looks for a source by itself.
private struct SourcesLooking: View {
    let request: SourcesRequest
    let desk: SourceDesk?
    let list: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 3) {
                Text(request.title.name).font(.headline).lineLimit(1)
                if let e = request.episodeLine { Text(e).font(.subheadline).foregroundStyle(Theme.inkMuted).lineLimit(1) }
            }
            ProgressView().controlSize(.large).padding(.vertical, 6)
            Text(desk?.awaited.map { tr("Waiting for {name}…", ["name": $0]) } ?? tr("Searching sources…")).font(.footnote).foregroundStyle(Theme.inkMuted)
                .contentTransition(.opacity).animation(Motion.quick, value: desk?.awaited)
            Button(tr("Sources"), systemImage: "list.bullet", action: list).buttonStyle(.glass)
        }
        .multilineTextAlignment(.center).padding(.horizontal, Theme.inset).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
