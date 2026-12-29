import HarborKit
import SwiftUI

@MainActor @Observable
final class EpisodeModel {
    let ref: EpisodeRef
    private(set) var page: EpisodePage?
    private(set) var score: Double?
    private(set) var talk: CommentsModel?
    private(set) var place: LibItem?
    private(set) var watched = false
    var revealed = false
    /// Nothing is known of it, by the show or by TMDB.
    private(set) var missing = false

    init(_ ref: EpisodeRef) { self.ref = ref }

    var note: EpisodeNote? { page?.note }
    var name: String { page?.note.name ?? ref.video.label }
    /// The larger still, else the list's, else the show's own picture.
    var art: String? { page?.note.still ?? ref.video.thumbnail ?? ref.title.backdrop }

    func load(_ model: AppModel, _ b: BrowseSession) async {
        await refresh(model)
        let m = ref.meta
        guard let at = ref.video.place else { withAnimation(Motion.quick) { missing = bare }; return }
        let tt = [m.imdbId, m.id].compactMap { $0 }.first { $0.hasPrefix("tt") }.map { String($0.prefix { $0 != ":" }) }
        async let scores = b.episodes.scores(imdb: tt, season: at.season, omdbKey: b.omdbKey)
        if let show = ref.show, let p = await b.episodes.page(show, at) { withAnimation(Motion.quick) { page = p } } else if bare { withAnimation(Motion.quick) { missing = true } }
        let s = await scores[at.key]
        withAnimation(Motion.quick) { score = s }
        if model.flag("showTraktComments"), talk == nil {
            await b.lists.connect()
            let ids = await b.browsing.trackedIds(of: m, facts: nil)
            if let t = b.lists.lists.traktComments(ids, episode: at) { withAnimation(Motion.quick) { talk = CommentsModel(t) } }
        }
    }

    private var bare: Bool { ref.video.title?.nilIfBlank == nil && ref.video.overview?.nilIfBlank == nil && ref.video.thumbnail == nil }

    func refresh(_ model: AppModel) async {
        place = await model.place(of: ref.title, imdb: ref.meta.imdbId)
        watched = await model.extras.lists.with(model.watched(ref.meta, place: place).episodes, ref.meta).contains(ref.video.key)
    }

    func resumeMs(_ model: AppModel) -> Int? {
        model.flag("resumePlayback") ? model.leftMs(ref.title, videoId: ref.video.id, imdb: ref.meta.imdbId) : nil
    }
}
