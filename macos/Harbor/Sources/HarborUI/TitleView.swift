import HarborKit
import SwiftUI

/// What a title page loads, in the TV's order: the details, then where the profile left it and
/// what it has seen, then the episode the page opens on.
@MainActor
@Observable
final class TitleModel {
    var ref: TitleRef
    var meta: Meta?
    var failed = false
    var place: LibItem?
    var watched: Set<String> = []
    var filmWatched = false
    var season = 1
    var opening: Opening?
    /// Settings: partly watched videos pick up where they were left.
    var resumes = true

    init(ref: TitleRef) { self.ref = ref }

    var seasons: [Int] {
        let all = Set((meta?.videos ?? []).map(\.season))
        let main = all.filter { $0 > 0 }.sorted()
        return main + (all.contains(0) ? [0] : [])
    }

    var episodes: [Video] {
        (meta?.videos ?? []).filter { $0.season == season }.sorted { $0.episode < $1.episode }
    }

    func load(_ model: AppModel) async {
        do {
            let m = try await model.meta(ref)
            meta = m
            ref = TitleRef(m).merging(ref)
        } catch {
            failed = meta == nil
        }
        await refresh(model)
    }

    func refresh(_ model: AppModel) async {
        guard let m = meta else { return }
        resumes = model.flag("resumePlayback")
        place = await model.place(of: ref, imdb: m.imdbId)
        let w = await model.watched(m, place: place)
        watched = w.episodes
        filmWatched = w.film
        if !ref.isMovie {
            let ordered = m.videos.filter { $0.season > 0 }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
            let inProgress = place.flatMap { $0.inProgress(point: model.point(m.id)) ? $0 : nil }
            opening = openingEpisode(ordered, watched: watched, asked: nil, place: inProgress, last: place, now: nowMs())
            season = opening?.episode.season ?? seasons.first ?? 1
        }
    }

    /// Where a film or episode was left, when it is the one asked about and not finished.
    func resumeMs(_ videoId: String) -> Int? {
        guard resumes, let state = place?.state, state.timeOffset > 5_000,
              state.videoId == nil || state.videoId == videoId || ref.isMovie,
              !positionFinished(timeOffset: state.timeOffset, duration: state.duration) else { return nil }
        return state.timeOffset
    }
}

private extension TitleRef {
    /// Details that arrived win; what the card already had fills what they lack.
    func merging(_ card: TitleRef) -> TitleRef {
        var t = self
        t.poster = t.poster ?? card.poster
        t.background = t.background ?? card.background
        t.logo = t.logo ?? card.logo
        return t
    }
}

/// A title's page (detail.tsx): the backdrop with its logo, facts and Play, then the story and,
/// for a show, its seasons and episodes with what was watched said in words under each picture.
struct TitleView: View {
    let model: AppModel
    let active: Bool
    @State private var title: TitleModel
    @State private var viewport: CGSize = .zero
    @State private var focus = -1
    /// Right of Play: the sources, Mark watched (on a film), then the trailer.
    @State private var button = Spot.play
    @State private var trailer = BackdropTrailer()
    @State private var trailers: [String] = []
    @State private var trailerPlace = CGRect.zero
    @State private var visible = 1.0
    private enum Spot: Hashable { case play, sources, watched, trailer }
    private var spots: [Spot] {
        [.play] + (picksSources ? [.sources] : []) + (marksFilm ? [.watched] : []) + (trailers.isEmpty ? [] : [.trailer])
    }
    @State private var hovered: String?
    @FocusState private var focused: Bool

    @State private var pastHero = false

    init(model: AppModel, ref: TitleRef, active: Bool) {
        self.model = model
        self.active = active
        _title = State(initialValue: TitleModel(ref: ref))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    hero
                    bodyContent
                }
            }
            .scrollIndicators(.automatic)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > $0.containerSize.height * 0.55 } action: { _, past in
                withAnimation(Motion.quick) { pastHero = past }
            }
            .onChange(of: focus) { _, f in
                withAnimation(Motion.quick) { proxy.scrollTo(f < 0 ? "top" : "ep\(f)", anchor: .center) }
            }
        }
        .background(Theme.canvas)
        .overlay(alignment: .top) {
            // Past the picture, words fade out before they reach the back button.
            LinearGradient(stops: [.init(color: Theme.canvas, location: 0), .init(color: Theme.canvas, location: 0.7), .init(color: Theme.canvas.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 128)
                .opacity(pastHero ? 1 : 0)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) { BackButton(action: model.back) }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .holdsKeys($focused, when: active && model.trailer == nil, model: model)
        .onChange(of: active) { _, on in if on { Task { await title.refresh(model) } } }
        .onChange(of: model.playback == nil) { _, closed in if closed && active { Task { await model.progressSaved(); await title.refresh(model) } } }
        .onKeyPress(.escape) { model.back(); return .handled }
        .onKeyPress(.upArrow) { move(-1) }
        .onKeyPress(.downArrow) { move(1) }
        .onSideKeys(side)
        .onKeyPress(.return) { activate(); return .handled }
        .task {
            await title.load(model)
            trailers = await model.extras.trailers.candidates(title.ref, meta: title.meta)
        }
    }

    // MARK: Hero

    static let backdropWidth: CGFloat = 1600

    private var hero: some View {
        let height = max(600, viewport.height * 0.78).rounded()
        let t = title.ref
        return ZStack(alignment: .bottomLeading) {
            ZStack {
                RemoteImage(t.poster, width: 200, height: 300)
                    .frame(minWidth: 0, maxWidth: .infinity).frame(height: height)
                    .blur(radius: 48).opacity(0.6).clipped()
                RemoteImage(t.backdrop, width: Self.backdropWidth, height: height)
                    .frame(minWidth: 0, maxWidth: .infinity).frame(height: height).clipped()
                BackdropReel(trailer: trailer).frame(height: height)
                LinearGradient(stops: [.init(color: Theme.canvas, location: 0), .init(color: Theme.canvas, location: 0.03),
                                       .init(color: Theme.canvas.opacity(0.55), location: 0.45), .init(color: .clear, location: 1)],
                               startPoint: .bottom, endPoint: .top)
            }
            .frame(height: height)
            .clipped()
            .backgroundExtensionEffect()
            LinearGradient(stops: [.init(color: Theme.canvas.opacity(0.85), location: 0), .init(color: Theme.canvas.opacity(0.35), location: 0.5), .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
            VStack(alignment: .leading, spacing: 0) {
                TitlePlate(title: t)
                facts.padding(.top, 24)
                actions.padding(.top, 32)
            }
            .padding(.horizontal, Theme.pageInset)
            .padding(.bottom, 56)
        }
        .frame(height: height)
        // A hairline of artwork shows along the bottom edge otherwise; cover it.
        .overlay(alignment: .bottom) { Theme.canvas.frame(height: 3).offset(y: 1).allowsHitTesting(false) }
        .overlay(alignment: .bottomTrailing) {
            TrailerSoundButton(model: model, trailer: trailer, title: t, place: .title).padding(.trailing, Theme.pageInset).padding(.bottom, 56)
        }
        .onGeometryChange(for: Double.self) { g in
            heroShare(g)
        } action: { visible = $0 }
        .runsTrailer(trailer, .title, model: model, title: t, meta: title.meta,
                     wanted: model.settings?["detailTrailerAutoplay"]?.bool == true && active && !model.playerCovers && model.trailer == nil, visible: visible)
        .modifier(ScrollUpTrailer(on: model.settings?["scrollUpTrailer"]?.bool == true && active && !trailers.isEmpty && !model.playerCovers && model.trailer == nil,
                                  atTop: visible >= 1, open: watchTrailer))
        .id("top")
    }

    private var facts: some View {
        let m = title.meta
        let year = m?.releaseInfo ?? title.ref.releaseInfo
        let parts: [String] = [year, (m?.genres ?? title.ref.genres).prefix(3).joined(separator: ", "), m?.runtime]
            .compactMap { $0 }.filter { !$0.isEmpty }
        return HStack(spacing: 12) {
            ForEach(parts, id: \.self) { Text($0) }
            if let r = m?.imdbRating ?? title.ref.imdbRating, !r.isEmpty {
                Text("IMDb \(r)")
            }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(Theme.inkMuted)
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button { playMain() } label: {
                Label(playLabel, systemImage: "play.fill")
            }
            .buttonStyle(OnArtButton(primary: true))
            .compositingGroup() // the button casts the shadow, not its words
            .lift(focus == -1 && button == .play && active, width: 160)
            .disabled(title.meta == nil && !title.ref.isMovie)
            if picksSources {
                Button { playMain(list: true) } label: { Label(tr("Sources"), systemImage: "list.bullet") }
                    .buttonStyle(OnArtButton())
                    .lift(focus == -1 && button == .sources && active, width: 160)
                    .disabled(title.meta == nil && !title.ref.isMovie)
                    .transition(.opacity)
            }
            if marksFilm, let m = title.meta {
                Button { toggleFilm(m) } label: {
                    Label(title.filmWatched ? tr("Watched") : tr("Mark watched"),
                          systemImage: title.filmWatched ? "checkmark" : "eye")
                }
                .buttonStyle(OnArtButton())
                .lift(focus == -1 && button == .watched && active, width: 160)
                .transition(.opacity)
                DownloadButton(model: model, title: title.ref, videoId: m.id, onArt: true).transition(.opacity)
            }
            if !trailers.isEmpty {
                Button(action: watchTrailer) { Label(tr("Trailer"), systemImage: "film") }
                    .buttonStyle(OnArtButton())
                    .lift(focus == -1 && button == .trailer && active, width: 130)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { trailerPlace = $0 }
                    .help(tr("Watch trailer"))
                    .transition(.opacity)
            }
            if title.failed {
                Text(tr("Couldn't load this title.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
            }
        }
        .animation(Motion.quick, value: title.meta != nil)
        .animation(Motion.quick, value: title.failed)
        .animation(Motion.quick, value: trailers.isEmpty)
    }

    private func watchTrailer() { model.showTrailer(TrailerRequest(title: title.ref, ids: trailers, origin: trailerPlace)) }

    private var playLabel: String {
        if model.extras.party.shared { return tr("Play Together") }
        if title.ref.isMovie {
            return title.resumeMs(title.ref.id) != nil ? tr("Resume") : tr("Play")
        }
        guard let o = title.opening else { return tr("Play") }
        let s = o.episode.season, e = o.episode.episode
        return o.resume && title.resumes ? tr("Resume S{s}:E{e}", ["s": s, "e": e]) : tr("Play S{s}:E{e}", ["s": s, "e": e])
    }

    /// The list has a button of its own where Play doesn't open it.
    private var picksSources: Bool { model.flag("instantPlay") }
    private var marksFilm: Bool { title.ref.isMovie && title.meta != nil && model.flag("showWatchedButton") }

    private func playMain(list: Bool = false) {
        if title.ref.isMovie {
            start(SourcesRequest(title: title.ref, videoId: title.meta?.id ?? title.ref.id, startMs: title.resumeMs(title.ref.id)), list: list)
        } else if let o = title.opening {
            play(o.episode, list: list)
        }
    }

    private func play(_ v: Video, list: Bool = false) {
        start(SourcesRequest(title: title.ref, videoId: v.id, episode: v, startMs: title.resumeMs(v.id)), list: list)
    }

    private func start(_ r: SourcesRequest, list: Bool) {
        if list { model.showSources(r) } else { model.launch(r) }
    }

    // MARK: Body

    private var bodyContent: some View {
        VStack(alignment: .leading, spacing: 40) {
            if let d = title.meta?.description ?? title.ref.description, !d.isEmpty {
                Text(d)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.ink.opacity(0.86))
                    .lineSpacing(3)
                    .frame(maxWidth: 720, alignment: .leading)
            }
            if !title.ref.isMovie, title.meta != nil, !title.seasons.isEmpty {
                episodesSection
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .padding(.top, 8)
        .padding(.bottom, 96)
    }

    private var episodesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(tr("Episodes")).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
                Menu {
                    ForEach(title.seasons, id: \.self) { s in
                        Button(seasonName(s)) { withAnimation(Motion.quick) { title.season = s; focus = -1 } }
                    }
                } label: {
                    Text(seasonName(title.season))
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .tint(Theme.ink)
                .fixedSize()
            }
            Text(tr("{n} episodes", ["n": title.episodes.count]))
                .font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                .padding(.bottom, 8)
            LazyVStack(alignment: .leading, spacing: 0) {
                let next = title.episodes.first { !title.watched.contains($0.key) }?.id
                ForEach(Array(title.episodes.enumerated()), id: \.element.id) { i, v in
                    episodeRow(v, index: i, next: v.id == next).id("ep\(i)")
                }
            }
            .id(title.season)
            .transition(.opacity)
            .padding(.horizontal, -16) // the rows' own inset, so the stills line up with the heading
        }
    }

    private func seasonName(_ s: Int) -> String { s == 0 ? tr("Specials") : tr("Season {n}", ["n": s]) }

    private func episodeRow(_ v: Video, index: Int, next: Bool) -> some View {
        let lit = (focus == index && active) || hovered == v.id
        let seen = title.watched.contains(v.key)
        // Shown while the pointer or the keyboard is on it.
        let mask = lit ? AppModel.Mask() : model.mask(watched: seen, next: next)
        let partWay = title.place?.state?.videoId == v.id ? title.place?.progress : nil
        return Button { play(v) } label: {
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    ZStack(alignment: .bottomLeading) {
                        RemoteImage(v.thumbnail ?? title.ref.backdrop, width: 200, height: 112)
                            .frame(width: 200, height: 112)
                            .hidden(mask.still, radius: 14)
                            .background(Theme.elevated)
                        if let p = partWay, p > 0, !seen {
                            Rectangle().fill(Theme.accent).frame(width: 200 * CGFloat(p), height: 3)
                        }
                        Text("\(v.episode)")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 6).frame(height: 20)
                            .background(.black.opacity(0.5), in: .rect(cornerRadius: 6))
                            .padding(8)
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                    .frame(width: 200, height: 112)
                    .clipShape(.rect(cornerRadius: 10))
                    .lift(lit, width: 200)
                    if seen {
                        Label(tr("Watched"), systemImage: "checkmark")
                            .font(Typeface.small)
                            .foregroundStyle(Theme.inkMuted)
                            .labelStyle(.titleAndIcon)
                    }
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(v.label).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                        .hidden(mask.title, radius: 5)
                    Text(meta(v)).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                    if let o = v.overview, !o.isEmpty, model.flag("showEpisodeDescription") {
                        Text(o).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).lineLimit(2).padding(.top, 2)
                            .hidden(mask.words, radius: 5)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                DownloadButton(model: model, title: title.ref, videoId: v.id, video: v, shown: lit)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 18)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.raised.opacity(lit ? 0.6 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? v.id : (hovered == v.id ? nil : hovered) }
        .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
        .contextMenu {
            if picksSources { Button(tr("Sources")) { play(v, list: true) } }
            if let m = title.meta {
                Button(seen ? tr("Mark as unwatched") : tr("Mark watched")) {
                    Task {
                        if await model.setWatched(m, video: v, on: !seen) {
                            withAnimation(Motion.quick) { if seen { title.watched.remove(v.key) } else { title.watched.insert(v.key) } }
                        }
                    }
                }
            }
        }
    }

    private func meta(_ v: Video) -> String {
        var parts = [tr("S{s} E{e}", ["s": v.season, "e": v.episode])]
        if let r = v.released, let ms = Optional(isoMs(r)), ms > 0 {
            parts.append(Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: Words.current.language))))
        }
        return parts.joined(separator: " · ")
    }

    private func move(_ by: Int) -> KeyPress.Result {
        let count = title.ref.isMovie ? 0 : title.episodes.count
        focus = min(max(focus + by, -1), count - 1)
        return .handled
    }

    /// Between the buttons beside Play; under them on a show, to the season before or after.
    private func side(_ by: Int) -> KeyPress.Result {
        withAnimation(Motion.quick) {
            if title.ref.isMovie || (focus < 0 && spots.count > 1 && (button != .play || by > 0)) {
                let all = spots, at = all.firstIndex(of: button) ?? 0
                button = all[min(max(at + by, 0), all.count - 1)]
            } else if let i = title.seasons.firstIndex(of: title.season), title.seasons.indices.contains(i + by) {
                title.season = title.seasons[i + by]
                focus = min(focus, 0)
            }
        }
        return .handled
    }

    private func toggleFilm(_ m: Meta) {
        Task {
            let on = !title.filmWatched
            if await model.setWatched(m, video: nil, on: on) { withAnimation(Motion.quick) { title.filmWatched = on } }
        }
    }

    private func activate() {
        if focus < 0 {
            switch spots.contains(button) ? button : .play {
            case .play: playMain()
            case .sources: playMain(list: true)
            case .watched: if let m = title.meta { toggleFilm(m) }
            case .trailer: watchTrailer()
            }
        } else if title.episodes.indices.contains(focus) { play(title.episodes[focus]) }
    }
}

/// The way back, in the same place on every page: on the page's own left margin.
struct BackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.backward")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.ink)
        .glassEffect(.regular.interactive(), in: .circle)
        .padding(.leading, Theme.pageInset)
        .padding(.top, 52)
        .help(tr("common.back"))
        .keyboardShortcut("[", modifiers: .command)
    }
}
