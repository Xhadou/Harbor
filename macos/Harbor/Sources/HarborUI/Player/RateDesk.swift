import HarborKit
import HarborPlayer
import Observation
import SwiftUI

/// The frame rate the subtitle is read at. It holds for one track of one film.
@MainActor
@Observable
final class RateDesk {
    @ObservationIgnored private unowned let model: PlayerModel
    private(set) var value: Double?
    private(set) var matches = false
    private(set) var film: Double?
    private(set) var failed = false
    var typing = false
    var draft = "25"

    init(model: PlayerModel) { self.model = model }

    var refusal: String? {
        let t = model.state.subtitleTracks.first(where: \.selected), sync = model.sync
        return SubtitleRate.refusal(hasTrack: t != nil, pictures: SubtitleRate.isPictures(t?.codec), second: model.state.subtitleTracks.contains(where: \.second),
                                    synced: sync.isBusy || sync.isApplied || sync.status == .offer, film: film)
    }

    func read() async {
        var found: Double?
        for name in ["estimated-vf-fps", "container-fps"] where found == nil { found = await model.player.property(name).flatMap(Double.init).flatMap { $0 > 0 ? $0 : nil } }
        film = found
        if value == nil { draft = SubtitleRate.text(found ?? 25) }
    }

    func apply(_ to: Double?, matching: Bool = false) {
        guard refusal == nil else { return }
        Task {
            let refused = await model.player.write("sub-fps", to.map { String($0) } ?? "0")
            withAnimation(Motion.quick) {
                failed = refused != nil
                guard !failed else { return }
                value = to
                matches = matching
                typing = to != nil && !matching && SubtitleRate.preset(to!) == nil
                if let to { draft = SubtitleRate.text(to) }
            }
            if !failed { model.tracks.set(rate: to) }
        }
    }

    /// The rate this subtitle was read at the last time.
    func bringBack(_ to: Double) async -> Bool {
        guard refusal == nil, await model.player.write("sub-fps", String(to)) == nil else { return false }
        value = to
        matches = film.map { SubtitleRate.same($0, to) } ?? false
        draft = SubtitleRate.text(to)
        return true
    }

    /// Another subtitle or film, or one that was timed by its sound: back to its own times.
    func reset() {
        failed = false; typing = false; matches = false
        guard value != nil else { return }
        value = nil
        model.player.set("sub-fps", "0")
    }
}

extension PlayerModel {
    /// Preview pictures from Seekr, once the film's length is known.
    func askSeekr() {
        guard let app, extras.seekPictures, !request.isLive, let duration = state.duration, duration > 0 else { return }
        let ids = [request.meta?.imdbId, app.browse?.ids.imdb(request.title.id), request.title.id].compactMap { $0 }, n = request.numbers
        seekPictures.ask(seekr: SeekrTrack.query(ids: ids, isSeries: !request.title.isMovie, season: n?.season, episode: n?.episode, duration: duration),
                         key: app.key("seekrApiKey"), http: app.outside)
    }
}

/// Puts the frame rate back when what it was set for goes.
struct RateKeeper: ViewModifier {
    let model: PlayerModel

    func body(content: Content) -> some View {
        let s = model.state.subtitleTracks
        content
            .onChange(of: "\(model.request.id)|\(s.first(where: \.selected)?.number ?? 0)|\(s.contains(where: \.second))") { model.rate.reset() }
            .onChange(of: model.sync.isBusy || model.sync.isApplied) { _, on in if on { model.rate.reset() } }
            .onChange(of: "\(model.request.id)|\(Int(model.state.duration ?? 0))", initial: true) { model.askSeekr() }
    }
}
