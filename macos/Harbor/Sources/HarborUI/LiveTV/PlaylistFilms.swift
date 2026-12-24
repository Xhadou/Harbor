import HarborKit
import Observation

/// The films and series of the playlists, one playlist at a time (views/playlist-vod.tsx).
@MainActor
@Observable
final class PlaylistFilms {
    enum Tab: String { case films, series }
    enum Phase: Equatable { case loading, ready, failed(LiveFailure) }

    @ObservationIgnored private unowned let live: LiveModel
    private(set) var phase = Phase.loading
    private(set) var refreshing = false
    private(set) var activeId: String?
    private(set) var library = VodLibrary()
    var tab = Tab.films { didSet { if tab != oldValue { open = nil } } }
    var query = "" { didSet { if query != oldValue { find() } } }
    private(set) var films: [VodFilm] = []
    private(set) var series: [VodSeries] = []
    /// The series that is open.
    private(set) var open: VodSeries?
    private(set) var opening = false
    private(set) var places: [String: VodPlace]
    /// How much of a large playlist is here, while the rest comes in.
    private var parts: [Bool: (read: Int, total: Int)] = [:]
    var coming: (read: Int, total: Int)? { parts[tab == .films] }
    @ObservationIgnored private var names = VodLibrary.Names(VodLibrary())
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var asking: Task<Void, Never>?
    /// What TMDB had for a name; an empty one is an answer too.
    @ObservationIgnored private var posters: [String: String] = [:]

    init(_ live: LiveModel) {
        self.live = live
        activeId = live.shelf.choice("vod")
        places = live.shelf.places
    }

    var active: PlaylistSource? { live.channelSources.first { $0.id == activeId } }

    @ObservationIgnored private var up = false
    func disappear() { up = false }

    /// The page is up, or the list of playlists changed under it.
    func appear() {
        up = true
        let was = activeId
        if active == nil { activeId = live.channelSources.first?.id }
        if activeId != was || phase != .ready || library.films.isEmpty && library.series.isEmpty { load() }
    }

    func select(_ id: String) {
        guard id != activeId else { return }
        activeId = id
        live.shelf.choose("vod", id)
        open = nil; query = ""
        library = VodLibrary(); names = .init(library); find()
        load()
    }

    func reload() {
        loading?.cancel()
        library = VodLibrary(); names = .init(library); open = nil; phase = .loading; find()
        // Settings lies over the page, which won't appear anew.
        if up { load() }
    }

    func load(force: Bool = false) {
        loading?.cancel()
        guard let s = active else { phase = .ready; return }
        let had = !library.films.isEmpty || !library.series.isEmpty
        if had { refreshing = true } else { phase = .loading }
        let container = live.container, keeper = live.library
        parts = [:]
        // One that is here already stays as it is until the new one is whole.
        let id = s.id
        let took: @Sendable (VodPart) -> Void = { [weak self] p in Task { @MainActor in self?.take(p, of: id) } }
        let arriving = had ? nil : took
        loading = Task {
            defer { if !Task.isCancelled { refreshing = false; parts = [:] } }
            do {
                let l = try await keeper.films(s, container: container, force: force, arriving: arriving)
                let n = await Task.detached(priority: .userInitiated) { VodLibrary.Names(l) }.value
                guard !Task.isCancelled else { return }
                library = l; names = n
                if l.films.isEmpty, !l.series.isEmpty, tab == .films, query.isEmpty { tab = .series }
                find()
                phase = .ready
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                if had { live.app.say(tr("Couldn't refresh this playlist. Showing the last copy."), "wifi.exclamationmark") }
                else { phase = .failed((error as? LiveFailure) ?? LiveFailure(error.localizedDescription)) }
            }
        }
    }

    /// A part of a playlist that has nothing to show yet.
    private func take(_ p: VodPart, of id: String) {
        guard id == activeId, loading?.isCancelled == false, phase == .loading || !parts.isEmpty, p.read > (parts[p.films]?.read ?? 0) else { return }
        parts[p.films] = (p.read, p.total)
        if p.films { library.films = p.library.films } else { library.series = p.library.series }
        names.take(p.names, films: p.films)
        find()
        phase = .ready
    }

    private func find() { films = library.films(query, names); series = library.series(query, names) }

    // MARK: A series

    func show(_ s: VodSeries) {
        open = s
        guard s.xtreamId != nil, s.episodes.isEmpty, let source = active else { return }
        opening = true
        asking?.cancel()
        let keeper = live.library
        asking = Task {
            let found = try? await keeper.episodes(source, s)
            guard !Task.isCancelled else { return }
            opening = false
            guard let found else { return live.app.say(tr("Couldn't load this title."), "wifi.exclamationmark") }
            if open?.id == s.id { open?.episodes = found }
            // Kept while the app runs: the next time, and the next episode, ask nobody.
            if let i = library.series.firstIndex(where: { $0.id == s.id }) { library.series[i].episodes = found; find() }
        }
    }

    func closeSeries() { open = nil; opening = false; asking?.cancel() }

    // MARK: Playing

    func play(_ f: VodFilm) {
        let t = TitleRef(id: f.id, type: "movie", name: f.title, poster: f.art, background: f.art, releaseInfo: f.year.map(String.init))
        live.app.start(request(t, nil, f.id, f.url, f.headers, by: active?.name))
    }

    func play(_ e: VodEpisode, of s: VodSeries) { live.app.start(request(e, of: s)) }

    private func request(_ e: VodEpisode, of s: VodSeries) -> PlaybackRequest {
        let t = TitleRef(id: s.id, type: "series", name: s.title, poster: s.art, background: s.art)
        let videos = s.episodes.map { Video(id: s.videoId($0), title: s.name(of: $0), season: $0.season, episode: $0.episode, thumbnail: $0.art ?? s.art, overview: $0.plot) }
        return request(t, Meta(id: s.id, type: "series", name: s.title, poster: s.art, background: s.art, videos: videos), s.videoId(e), e.url, e.headers, by: active?.name)
    }

    private func request(_ t: TitleRef, _ meta: Meta?, _ video: String, _ url: String, _ headers: [String: String], by playlist: String?) -> PlaybackRequest {
        PlaybackRequest(title: t, meta: meta, videoId: video, source: LiveModel.source(url, title: t.name, from: playlist ?? "", headers: headers),
                        startMs: live.app.flag("resumePlayback") ? places[video]?.resumeMs : nil)
    }

    /// Another episode of what plays, for the player's own buttons.
    func episode(_ titleId: String, _ videoId: String) -> PlaybackRequest? {
        guard let s = open?.id == titleId ? open : library.series.first(where: { $0.id == titleId }), let e = s.episodes.first(where: { s.videoId($0) == videoId }) else { return nil }
        return request(e, of: s)
    }

    func keep(_ videoId: String, ms: Int, of: Int) {
        places[videoId] = VodPlace(ms: ms, of: of, at: nowMs())
        live.shelf.save(places: places)
    }

    /// The episode to go on with: the one that was begun last, or the one after it.
    func following(_ s: VodSeries) -> VodEpisode? {
        let last = s.episodes.indices.filter { places[s.videoId(s.episodes[$0])] != nil }.max { places[s.videoId(s.episodes[$0])]!.at < places[s.videoId(s.episodes[$1])]!.at }
        guard let i = last else { return s.episodes.first }
        return places[s.videoId(s.episodes[i])]!.isSeen ? s.episodes.indices.contains(i + 1) ? s.episodes[i + 1] : s.episodes.first : s.episodes[i]
    }

    // MARK: Pictures

    /// TMDB's poster where it knows the name, asked for when the card is seen.
    func poster(film: Bool, _ name: String, _ year: Int?) async -> String? {
        let k = "\(film)|\(name.lowercased())|\(year ?? 0)"
        if let known = posters[k] { return known.isEmpty ? nil : known }
        guard let tmdb = live.app.browse?.browsing.tmdb, tmdb.hasKey, let found = try? await tmdb.poster(film: film, name: name, year: year) else { return nil }
        posters[k] = found
        return found
    }
}
