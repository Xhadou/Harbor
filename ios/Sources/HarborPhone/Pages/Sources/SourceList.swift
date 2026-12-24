import HarborKit
import SwiftUI

/// A video's sources, best match on top. It looks for them itself, unless it is given a `finder` that does.
struct SourceList: View {
    let request: SourcesRequest
    let onPick: (ScoredStream) -> Void
    private let given: SourceFinder?
    @Environment(AppModel.self) private var app
    @State private var own: SourceFinder?

    init(request: SourcesRequest, onPick: @escaping (ScoredStream) -> Void) { self.request = request; given = nil; self.onPick = onPick }
    init(request: SourcesRequest, finder: SourceFinder?, onPick: @escaping (ScoredStream) -> Void) { self.request = request; given = finder; self.onPick = onPick }

    var body: some View {
        Group {
            if let f = given ?? own { SourceRows(finder: f, onPick: onPick) } else { Color.clear }
        }
        .task(id: Turn(request: request, n: own?.turn ?? 0)) {
            guard given == nil else { return }
            if own?.request == request { await own?.search(app) } else { own = SourceFinder(request); await own?.search(app) }
        }
    }

    private struct Turn: Hashable { var request: SourcesRequest, n: Int }
}

private struct SourceRows: View {
    @Bindable var finder: SourceFinder
    let onPick: (ScoredStream) -> Void
    @Environment(AppModel.self) private var app

    private var desk: SourceDesk { finder.desk }

    var body: some View {
        List {
            if finder.stage == .list {
                SourceNotices(finder: finder)
                if let saved { Section { savedRow(saved) } }
                if !finder.rows.isEmpty {
                    Section { ForEach(finder.rows) { s in row(s) } } footer: { if !desk.done { waiting } }
                        .listRowBackground(Color.white.opacity(0.07))
                    SourceFailures(finder: finder)
                } else if !desk.done, finder.state.all.isEmpty { SourcesWaiting() }
            }
        }
        .listStyle(.insetGrouped).scrollContentBackground(.hidden).contentMargins(.top, 6, for: .scrollContent)
        .refreshable { finder.turn += 1 }
        .overlay {
            if finder.stage == .nobody { AddSource(finder: finder) } else if desk.done, finder.rows.isEmpty, saved == nil { SourcesNone(finder: finder) }
        }
        // Rows that come while somebody reads further down go under the others, and to their place at the top again.
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 40 } action: { _, down in
            finder.state.holding = down
            if !down, finder.state.changed { finder.change(app, asked: false) }
        }
        .onChange(of: desk.found.raw) { finder.change(app, asked: false) }
        .onChange(of: app.failedSources.keys) { finder.change(app, asked: false) }
        .onChange(of: desk.gaveUp) { if desk.gaveUp { finder.leaveToViewer(app) } }
        .onChange(of: app.findsNothing) { if finder.stage == .nobody, !app.findsNothing { finder.turn += 1 } }
    }

    private var saved: DownloadItem? { finder.request.download ? nil : app.extras.downloads.saved(title: finder.request.title.id, video: finder.request.videoId) }

    private func savedRow(_ d: DownloadItem) -> some View {
        Button { app.extras.downloads.play(d) } label: {
            Label(tr("Saved offline"), systemImage: "arrow.down.circle.fill").font(.body.weight(.semibold)).foregroundStyle(Theme.ink).frame(minHeight: 44)
        }
        .listRowBackground(Color.white.opacity(0.07))
    }

    private var waiting: some View {
        HStack(spacing: 8) { ProgressView().controlSize(.small); Text(tr("Searching sources…")) }
            .frame(maxWidth: .infinity).padding(.vertical, 8).transition(.opacity)
    }

    private func row(_ s: TableSource) -> some View {
        let stream = s.source.parsed.stream
        return Button { press(s) } label: {
            SourceRow(words: SourceWords(s, services: app.pickDebrids), note: s.id == finder.state.last ? tr("Played last") : s.id == finder.best ? tr("Best match") : nil,
                      failed: app.failedSources.has(stream))
        }
        .contextMenu {
            if !finder.request.download, !s.opensPage {
                Button(tr("Play"), systemImage: "play") { press(s) }
                if app.canDownload { Button(tr("Download this version"), systemImage: "arrow.down.to.line") { app.download(s.source, for: finder.filled) } }
            }
            if app.active?.kid != true { SourceDeeds(source: s.source.parsed) }
        }
    }

    private func press(_ s: TableSource) {
        if s.opensPage {
            if let url = s.source.parsed.stream.externalUrl.flatMap(URL.init), ["http", "https"].contains(url.scheme?.lowercased() ?? "") { System.open(url) }
            return
        }
        guard finder.allows(s, app) else { return }
        app.failedSources.remove(s.source.parsed.stream)
        app.asking(s.source.parsed) { onPick(s.source) }
    }
}

/// What a source's menu has besides playing it.
private struct SourceDeeds: View {
    let source: ParsedStream
    @Environment(AppModel.self) private var app

    var body: some View {
        let center = app.extras.debrids
        if center.canQueue(source), let service = center.desk.fetcher {
            let queued = center.isQueued(source)
            Button(tr(queued ? "Queued on {provider}" : "Cache on {provider}", ["provider": service.name]), systemImage: "icloud.and.arrow.down") { center.queue(source) }.disabled(queued || center.sending != nil)
        }
        if let link = source.stream.link {
            Button(tr(link.hasPrefix("magnet:") ? "Copy magnet link" : "Copy link"), systemImage: "link") {
                System.copy(link)
                app.say(tr("Copied to clipboard"), "checkmark")
            }
        }
    }
}

private struct SourceRow: View {
    let words: SourceWords
    let note: String?
    let failed: Bool
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        // Side by side, or under each other where the text is large.
        Group {
            if type.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) { quality; facts(beside: false); mark }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 14) { quality.frame(minWidth: 58, alignment: .leading); facts(beside: true) }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }

    private var quality: some View { Text(words.quality).font(.headline).foregroundStyle(failed ? Theme.inkMuted : Theme.ink) }
    @ViewBuilder private var mark: some View { if let note { Text(note).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(1).fixedSize() } }

    /// `beside`: the mark stands at the end of the first line, so the others have the whole width.
    private func facts(beside: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if !words.picture.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) { Text(words.picture).font(.subheadline).foregroundStyle(Theme.ink.opacity(failed ? 0.6 : 0.9)); if beside { Spacer(minLength: 0); mark } }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) { Text(words.origin).font(.footnote).foregroundStyle(Theme.inkMuted); if beside, words.picture.isEmpty { Spacer(minLength: 0); mark } }
            if failed { Text(tr("Unavailable, try another.")).font(.footnote).foregroundStyle(Theme.danger) }
        }
        .multilineTextAlignment(.leading)
    }
}

/// The rows' own shape while the first answer is on its way.
private struct SourcesWaiting: View {
    @State private var dim = false

    var body: some View {
        Section {
            ForEach(0..<4, id: \.self) { _ in
                HStack(spacing: 14) {
                    bar(40, 16)
                    VStack(alignment: .leading, spacing: 7) { bar(150, 12); bar(100, 10) }
                }
                .frame(minHeight: 44)
            }
        }
        .listRowBackground(Color.white.opacity(0.07)).opacity(dim ? 0.4 : 1)
        .animation(.easeInOut(duration: 0.9).repeatForever(), value: dim).onAppear { dim = true }
        .accessibilityElement(children: .ignore).accessibilityLabel(tr("Searching sources…"))
    }

    private func bar(_ w: CGFloat, _ h: CGFloat) -> some View { RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.12)).frame(width: w, height: h) }
}
