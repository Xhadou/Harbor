import HarborKit
import SwiftUI

extension AppModel {
    /// The phone has one layout.
    func pickerLayout(_ r: SourcesRequest) -> PickerLayout { .list }
}

/// A search for a video's sources and what is shown of it meanwhile (PickerPage on the Mac).
@MainActor @Observable
final class SourceFinder {
    enum Stage: Equatable {
        /// Something is to start by itself.
        case looking
        case list
        /// Nobody to ask for a source.
        case nobody
    }

    let request: SourcesRequest
    let desk = SourceDesk(), state = PickerState()
    private(set) var meta: Meta?
    private(set) var stage: Stage
    private(set) var rows: [TableSource] = []
    private(set) var best: String?
    /// Everybody has answered, and what they said is in the rows: only then can there be none.
    private(set) var over = false
    var none: Bool { over && rows.isEmpty }
    /// Why the source pressed last can't be opened.
    var trouble: String?
    /// The same in words, of one that was to be saved.
    var refused: String?
    /// Turned to search once more, with every addon asked anew.
    var turn = 0

    init(_ request: SourcesRequest) {
        self.request = request
        stage = request.auto == nil ? .list : .looking
    }

    var filled: SourcesRequest { request.filled(meta) }

    /// Where a search that started nothing ends.
    static func ends(raw: Int, saved: Bool, findsNothing: Bool, mayAdd: Bool) -> Stage { raw == 0 && !saved && findsNothing && mayAdd ? .nobody : .list }

    /// Runs until every addon has answered. `plays`: what starts by itself, where something is to.
    func search(_ app: AppModel, plays: (ScoredStream, [ScoredStream]) -> Void = { _, _ in }) async {
        let again = turn > 0, auto = again ? nil : request.auto
        over = false
        if again { show(.list) }
        // Watched here and not by the list, which isn't there while something is looked for.
        let left = Task { for await up in Observations({ self.desk.gaveUp }) where up { change(app, asked: true); show(.list); break } }
        defer { left.cancel() }
        async let run: Void = desk.run(request, model: app, partial: auto == nil, again: again, auto: auto)
        async let details = try? app.meta(request.title)
        if let m = await details { withAnimation(Motion.quick) { meta = m } }
        await run
        guard !Task.isCancelled else { return }
        if auto != nil, !desk.gaveUp, let start = app.starting(desk.order) { return plays(start.pick, start.others) }
        // It was to start and nothing could: the list then, whole.
        if !desk.done { await desk.run(request, model: app, partial: true) }
        guard !Task.isCancelled else { return }
        if !again, !request.download { app.extras.debrids.prepare(desk.found.playable, for: filled) }
        change(app, asked: false)
        over = true
        let saved = app.extras.downloads.saved(title: request.title.id, video: request.videoId) != nil
        show(Self.ends(raw: desk.found.raw, saved: saved, findsNothing: app.findsNothing, mayAdd: app.mayAddAddons))
    }

    /// The viewer picks after all: what there is by now, while the rest still comes.
    func leaveToViewer() { desk.leaveToViewer() }

    /// `asked`: by the viewer, so rows that were held give way.
    func change(_ app: AppModel, asked: Bool) {
        withAnimation(Motion.pick(Motion.quick, reduce: System.reducesMotion)) {
            state.refresh(desk, request: filled, model: app, asked: asked)
            // While somebody is among them the first one stays the first.
            let top = state.holding && !asked ? state.rows.first { $0.id == best }?.source ?? desk.found.primary : desk.found.primary
            (rows, best) = SourceOrder.bestFirst(state.rows, best: top, sort: app.sourceSort)
        }
    }

    func loosen(_ to: StreamChoices.Safety, _ app: AppModel) {
        Task { await desk.loosen(to); change(app, asked: true) }
    }

    /// Whether it may be opened; what is wrong with it stands over the list otherwise.
    func allows(_ s: TableSource, _ app: AppModel) -> Bool {
        let code = PickTrouble.code(s.source.parsed.stream, services: !app.pickDebrids.isEmpty, peers: false)
        withAnimation(Motion.quick) { trouble = code; refused = nil }
        return code == nil
    }

    /// Whether it is being saved; the list says why where it isn't.
    func saves(_ s: ScoredStream, _ app: AppModel) -> Bool {
        let why = app.save(s, for: filled)
        withAnimation(Motion.quick) { refused = why }
        return why == nil
    }

    private func show(_ s: Stage) { withAnimation(Motion.pick(Motion.open, reduce: System.reducesMotion)) { stage = s } }
}
