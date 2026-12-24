import HarborKit
import Observation
import SwiftUI

/// A video's sources inside the player, as its addons answer, and how the viewer narrowed them down.
@MainActor
@Observable
final class SourceList {
    private(set) var desk = SourceDesk()
    private(set) var busy = false
    private(set) var listing = SourceSwitch.Listing()
    private(set) var rows: [SourceSwitch.Row] = []
    private(set) var groups: [SourceSwitch.Group] = []
    private(set) var languages: [String] = []
    var narrow = SourceSwitch()
    var filtersOpen = false
    /// The addons' logos, by id.
    @ObservationIgnored private(set) var logos: [String: String] = [:]
    /// The pointer is on the rows: none moves away from under it.
    @ObservationIgnored var holding = false
    @ObservationIgnored private var changed = false
    @ObservationIgnored private var key = ""
    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private var work: Task<Void, Never>?

    init(app: AppModel) { self.app = app }

    /// Those that play here, best first; nil until there are any or all have answered.
    var streams: [ScoredStream]? { busy && desk.found.all.isEmpty ? nil : desk.found.playable }

    func load(_ r: SourcesRequest, again: Bool = false) {
        let key = "\(r.title.id)|\(r.videoId)"
        guard let app, again || key != self.key else { return }
        if key != self.key {
            self.key = key
            desk = SourceDesk(); listing = .init(); rows = []; groups = []
            languages = AutoChoice.languages(app.settings, anime: isAnime(id: r.title.id, genres: r.title.genres), original: nil)
            narrow = SourceSwitch(languagesOnly: app.flag("requirePreferredLanguage") && !languages.isEmpty)
            logos = Dictionary((app.browse?.descriptors ?? []).compactMap { d in AddonManager.logo(d).flatMap { l in d["manifest"]?["id"]?.text.map { ($0, l) } } }) { a, _ in a }
        }
        busy = true
        work?.cancel()
        work = Task { [weak self, weak app, desk] in
            guard let app else { return }
            await desk.run(r, model: app, partial: true, again: again)
            guard let self, !Task.isCancelled else { return }
            withAnimation(Motion.quick) { self.busy = false }
        }
    }

    /// All there are, for a television that needs another one: looked for now where the list was never opened.
    func all(for r: SourcesRequest) async -> [ScoredStream] {
        load(r)
        let until = Date().addingTimeInterval(12)
        while busy, Date() < until { try? await Task.sleep(for: .milliseconds(100)) }
        return streams ?? []
    }

    /// Nobody waits for the rest any more.
    func stop() { work?.cancel(); work = nil }

    /// `asked`: by the viewer, so that held rows give way.
    func arrange(playing: String?, host: RoomSource?, asked: Bool) {
        guard let app else { return }
        var narrow = narrow
        let list = narrow.list(desk.found, playing: playing, host: host, languages: languages, services: !app.pickDebrids.isEmpty, sort: app.sourceSort)
        if narrow != self.narrow { self.narrow = narrow }
        listing = list
        let kept = SourcePick.growing(rows, list.rows, holding: holding && !asked && !rows.isEmpty) { $0.id }
        rows = kept.rows
        changed = kept.changed
    }

    func group() {
        let now = SourceSwitch.groups(desk.found.playable), by = Dictionary(now.map { ($0.id, $0) }) { a, _ in a }
        let kept = SourcePick.growing(groups.map(\.id), now.map(\.id), holding: holding && !groups.isEmpty) { $0 }
        groups = kept.rows.compactMap { by[$0] }
        changed = kept.changed
    }

    /// The pointer left the rows. True when they have another order by now.
    func letGo() -> Bool { holding = false; return changed }
}
