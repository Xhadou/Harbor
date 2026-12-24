import HarborKit
import SwiftUI

struct TitlePage: View {
    let model: PhoneModel
    let ref: TitleRef
    @State private var meta: Meta?
    @State private var season = 1
    @State private var watched: Set<String> = []
    @State private var places: [String: (ms: Int, of: Int)] = [:]
    @State private var next: Video?
    @State private var choosing: Playing?
    @State private var whole = false

    /// What is known of it now: the card's own words until its page has come.
    private var title: TitleRef {
        guard let meta else { return ref }
        var t = TitleRef(meta)
        t.id = ref.id; t.type = ref.type
        t.poster = t.poster ?? ref.poster; t.background = t.background ?? ref.background; t.logo = t.logo ?? ref.logo
        return t
    }

    var body: some View {
        GeometryReader { g in
            let wide = g.size.width
            ScrollView {
                VStack(spacing: 18) {
                    top(wide)
                    VStack(spacing: 14) {
                        buttons
                        if let words = title.description, !words.isEmpty {
                            Text(words).font(.system(size: 15)).lineSpacing(3).foregroundStyle(Theme.inkMuted).lineLimit(whole ? nil : 4)
                                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                .onTapGesture { withAnimation(Motion.press) { whole.toggle() } }
                        }
                        if !title.genres.isEmpty {
                            Text(title.genres.prefix(4).map { tr($0) }.joined(separator: " · ")).font(.system(size: 13)).foregroundStyle(Theme.inkSubtle).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, Theme.inset).frame(maxWidth: 760)
                    if let meta, !title.isMovie, !meta.videos.isEmpty { episodes(meta).frame(maxWidth: 760) }
                }
                .frame(width: wide).padding(.bottom, 40)
            }
            .ignoresSafeArea(edges: .top).scrollIndicators(.hidden)
        }
        .background(Theme.canvas).toolbarBackground(.hidden, for: .navigationBar)
        .task { await load() }
        .onChange(of: model.playing == nil) { _, closed in if closed { Task { await mark() } } }
        .sheet(item: $choosing) { p in
            SourcesSheet(model: model, play: p).presentationDetents([.medium, .large]).presentationDragIndicator(.visible).presentationBackground(.ultraThinMaterial)
        }
    }

    private func top(_ wide: CGFloat) -> some View {
        let h = min(wide * 1.08, 560)
        return Picture(title.wide, or: title.backdrop, side: max(wide, h * 1.4))
            // Exactly the page's width: a picture that fills its place would otherwise widen the whole page.
            .frame(width: wide, height: h).clipped()
            .overlay { LinearGradient(stops: [.init(color: .black.opacity(0.3), location: 0), .init(color: .clear, location: 0.25), .init(color: Theme.canvas.opacity(0.2), location: 0.5), .init(color: Theme.canvas, location: 1)], startPoint: .top, endPoint: .bottom) }
            .overlay(alignment: .bottom) {
                VStack(spacing: 12) {
                    TitleMark(title: title, width: min(wide * 0.7, 420), height: 110)
                    Text(facts).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.inkMuted)
                }
                .padding(.horizontal, Theme.inset)
            }
    }

    private var facts: String {
        [title.releaseInfo, title.runtime, title.imdbRating.flatMap { $0.isEmpty ? nil : "IMDb \($0)" }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var main: Playing {
        guard !title.isMovie, let next else { return Playing(title: title, meta: meta, videoId: meta?.defaultVideo ?? ref.id, startMs: places[ref.id]?.ms) }
        return playing(next)
    }

    private func playing(_ v: Video) -> Playing { Playing(title: title, meta: meta, videoId: v.id, episode: v, startMs: places[v.id]?.ms) }

    @ViewBuilder private var buttons: some View {
        let p = main, going = p.startMs != nil, ready = title.isMovie || next != nil
        HStack(spacing: 10) {
            MainButton(words: [tr(going ? "Resume" : "Play"), p.line.map { $0.components(separatedBy: " · ")[0] }].compactMap { $0 }.joined(separator: " "), symbol: "play.fill", busy: !ready && meta == nil) {
                // Carrying on goes straight to the film; a first play shows what there is to choose from.
                if going { model.playing = p } else { choosing = p }
            }
            if going {
                Button { choosing = p } label: { Image(systemName: "list.bullet").font(.system(size: 17, weight: .semibold)).frame(width: 50, height: 50).glassEffect(.regular.interactive(), in: .circle) }
                    .buttonStyle(Pressed()).accessibilityLabel(tr("Sources")).transition(.scale.combined(with: .opacity))
            }
        }
        .disabled(!ready).animation(Motion.quick, value: going)
        if let id = p.startMs == nil ? nil : p.videoId, let at = places[id], at.of > 0 { Progress(share: Double(at.ms) / Double(at.of)).padding(.horizontal, 24) }
    }

    // MARK: Episodes

    private func episodes(_ meta: Meta) -> some View {
        let seasons = Set(meta.videos.map(\.season)).sorted { ($0 == 0 ? 1 : 0, $0) < ($1 == 0 ? 1 : 0, $1) }
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(tr("Episodes")).font(.system(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if seasons.count > 1 {
                    Menu {
                        Picker(tr("Season"), selection: $season.animation(Motion.quick)) { ForEach(seasons, id: \.self) { Text(name($0)).tag($0) } }
                    } label: {
                        HStack(spacing: 6) { Text(name(season)); Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .bold)) }
                            .font(.system(size: 15, weight: .semibold)).padding(.horizontal, 14).frame(height: 36).glassEffect(.regular.interactive(), in: .capsule)
                    }
                }
            }
            LazyVStack(spacing: 18) {
                ForEach(meta.videos.filter { $0.season == season }.sorted { $0.episode < $1.episode }, id: \.id) { v in
                    Button { if places[v.id] != nil { model.playing = playing(v) } else { choosing = playing(v) } } label: { row(v) }.buttonStyle(Pressed(scale: 0.98))
                        .contextMenu { Button(tr("Sources"), systemImage: "list.bullet") { choosing = playing(v) } }
                }
            }
        }
        .padding(.horizontal, Theme.inset).padding(.top, 10)
    }

    private func name(_ season: Int) -> String { season == 0 ? tr("Specials") : tr("Season {n}", ["n": season]) }

    private func row(_ v: Video) -> some View {
        let seen = watched.contains(SeasonEpisode(season: v.season, episode: v.episode).key), at = places[v.id]
        return HStack(alignment: .top, spacing: 14) {
            Picture(url: v.thumbnail, side: 140) { Text(verbatim: "\(v.episode)").font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.inkSubtle) }
                .frame(width: 140, height: 79).background(Theme.elevated)
                .overlay(alignment: .bottom) { if let at, at.of > 0 { Progress(share: Double(at.ms) / Double(at.of)).padding(7) } }
                .clipShape(.rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "\(v.episode). \(v.title ?? v.name ?? tr("Episode {n}", ["n": v.episode]))").font(.system(size: 15, weight: .medium)).lineLimit(2)
                if seen { Text(tr("Watched")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted) } else if let day = Self.day(v.released) { Text(day).font(.system(size: 13)).foregroundStyle(Theme.inkMuted) }
                if let o = v.overview, !o.isEmpty { Text(o).font(.system(size: 13)).foregroundStyle(Theme.inkSubtle).lineLimit(2) }
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle()).accessibilityElement(children: .combine)
    }

    private static func day(_ iso: String?) -> String? {
        guard let iso, let d = try? Date(iso + (iso.count == 10 ? "T00:00:00Z" : ""), strategy: iso.contains(".") ? .iso8601.year().month().day().time(includingFractionalSeconds: true) : .iso8601) else { return nil }
        return d.formatted(.dateTime.day().month().year())
    }

    // MARK: Loading

    private func load() async {
        if meta == nil {
            let got = try? await model.client.meta(model.addons, type: ref.isMovie ? "movie" : "series", id: ref.id, name: ref.name)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { meta = got }
        }
        await mark(first: true)
    }

    /// Reads again what was seen and where things were left.
    private func mark(first: Bool = false) async {
        guard let meta else { places[ref.id] = await model.left(title, videoId: ref.id); return }
        if title.isMovie { let at = await model.left(title, videoId: ref.id); withAnimation(Motion.quick) { places[ref.id] = at }; return }
        let seen = await model.watched(meta)
        var found: [String: (ms: Int, of: Int)] = [:]
        for v in meta.videos { if let at = await model.left(title, videoId: v.id) { found[v.id] = at } }
        let order = meta.videos.filter { $0.season > 0 }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
        let going = model.home.continueWatching.first { $0.title.id == ref.id }?.videoId
        let on = order.first { $0.id == going } ?? order.first { found[$0.id] != nil }
            ?? order.first { !seen.contains(SeasonEpisode(season: $0.season, episode: $0.episode).key) } ?? order.first
        withAnimation(Motion.quick) {
            watched = seen; places = found; next = on
            if first, let on { season = on.season }
        }
    }
}

/// The sources of one video, best first. The first is what pressing Play would take.
struct SourcesSheet: View {
    let model: PhoneModel
    let play: Playing
    @State private var list = SourceList()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(play.title.name).font(.system(size: 20, weight: .bold)).lineLimit(1)
                    if let l = play.line { Text(l).font(.system(size: 14)).foregroundStyle(Theme.inkMuted).lineLimit(1) }
                }
                .padding(.bottom, 8)
                ForEach(Array(list.found.enumerated()), id: \.element.parsed.stream.url) { i, s in
                    Button { start(s) } label: { row(s, best: i == 0) }.buttonStyle(Pressed(scale: 0.98))
                }
                if !list.done { ProgressView().frame(maxWidth: .infinity).padding(24) } else if list.found.isEmpty {
                    Text(tr("No sources found")).foregroundStyle(Theme.inkMuted).frame(maxWidth: .infinity).padding(40)
                }
            }
            .padding(.horizontal, Theme.inset).padding(.top, 28).padding(.bottom, 20)
        }
        .foregroundStyle(Theme.ink)
        .task { await list.load(model, title: play.title, videoId: play.videoId) }
    }

    private func row(_ s: ScoredStream, best: Bool) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(s.quality).font(.system(size: 16, weight: .semibold))
                Text(s.facts).font(.system(size: 13)).foregroundStyle(best ? .black.opacity(0.65) : Theme.inkMuted)
                Text(s.file).font(.system(size: 11)).foregroundStyle(best ? .black.opacity(0.5) : Theme.inkSubtle).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
            Image(systemName: "play.fill").font(.system(size: 15)).opacity(best ? 1 : 0.5)
        }
        .foregroundStyle(best ? .black : Theme.ink)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(best ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.08)), in: .rect(cornerRadius: 16)).contentShape(.rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    private func start(_ s: ScoredStream) {
        var p = play
        p.source = s
        dismiss()
        // The player comes up once the sheet has gone: one can't be shown over the other.
        Task { try? await Task.sleep(for: .milliseconds(350)); model.playing = p }
    }
}
