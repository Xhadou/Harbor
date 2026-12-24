import HarborKit
import SwiftUI

/// One episode's page: its still, its story, who is in it and what is said of it.
struct EpisodeView: View {
    let page: Page
    var body: some View { if case .episode(let ref) = page { EpisodePage(ref: ref) } }
}

private struct EpisodePage: View {
    let ref: EpisodeRef
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var width
    @State private var it: EpisodeModel?
    @State private var past = false
    @State private var comments = false

    private var veiled: Bool { app.flag("hideSpoilers") && app.flag("blurEpisodes") && it?.revealed != true && it?.watched != true }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.rows) {
                hero
                if let o = it?.note?.overview ?? ref.video.overview, !o.isEmpty { StoryPart(words: o) }
                if let p = it?.page {
                    let people = p.people.compactMap { c in c.id.map { PersonRef(number: $0, name: c.name, photo: c.photo, note: c.character) } }
                    if !people.isEmpty { PeopleShelf(title: tr("Guest Stars · {n}", ["n": people.count]), people: people).transition(.opacity) }
                    if !p.stills.isEmpty { stills(p.stills).transition(.opacity) }
                }
                if it?.talk != nil {
                    Button { comments = true } label: { MoreRow(words: tr("Trakt Comments")) }.buttonStyle(.plain).padding(.horizontal, Theme.inset).transition(.opacity)
                }
            }
            .padding(.bottom, 40)
        }
        .ignoresSafeArea(edges: .top).background(Theme.canvas).scrollIndicators(.hidden)
        .overlay {
            if it?.missing == true {
                Nothing(symbol: "rectangle.slash", title: tr("Episode Not Found"), text: tr("Episode information is not available"), action: tr("View Series")) { app.open(ref.title) }
                    .background(Theme.canvas).transition(.opacity)
            }
        }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > width * 0.9 } action: { _, now in withAnimation(Motion.quick) { past = now } }
        .navigationTitle(ref.title.name).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Text(it?.name ?? ref.video.label).font(.headline).lineLimit(1).opacity(past ? 1 : 0).accessibilityHidden(!past) } }
        .sheet(isPresented: $comments) { if let t = it?.talk { CommentsSheet(talk: t).environment(app) } }
        .onAppear { if it == nil { it = EpisodeModel(ref) } else { Task { await it?.refresh(app) } } }
        .onChange(of: app.playback == nil) { _, closed in if closed { Task { await app.progressSaved(); await it?.refresh(app) } } }
        .task(id: it == nil) { if let it, let b = app.browse, it.page == nil { await it.load(app, b) } }
    }

    private var hero: some View {
        let v = ref.video, tall = min(520, width * 1.1)
        return Banner(url: veiled ? ref.title.backdrop : it?.art ?? v.thumbnail ?? ref.title.backdrop, height: tall) {
            VStack(spacing: 12) {
                Button { app.open(ref.title) } label: { Text(ref.title.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.72)).lineLimit(1).frame(minHeight: 30).contentShape(.rect) }.buttonStyle(.sinks)
                Text(it?.name ?? v.label).font(.title.bold()).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.7).contentTransition(.opacity).accessibilityAddTraits(.isHeader)
                Text(facts).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.72)).multilineTextAlignment(.center).lineLimit(2).contentTransition(.opacity)
                HStack(spacing: 12) {
                    MainButton(it?.resumeMs(app) != nil ? tr("Resume") : tr("Play Episode"), symbol: "play.fill") { start(list: false) }
                    RoundButton("list.bullet", tr("Sources")) { start(list: true) }
                    if veiled { RoundButton("eye", tr("Reveal episode artwork")) { withAnimation(Motion.open) { it?.revealed = true } }.transition(.opacity) }
                }
                .padding(.top, 4)
            }
            .foregroundStyle(Theme.ink).padding(.horizontal, Theme.inset).frame(maxWidth: 520)
        }
    }

    private var facts: String {
        let v = ref.video, score = it?.score ?? it?.note?.vote
        return TitleLine.joined([EpisodeWords.number(v), it?.watched == true ? tr("Watched") : nil, EpisodeText.date(v.released).map { tr("Aired {date}", ["date": $0]) }, it?.note?.runtime.map { tr("{n} min", ["n": $0]) },
                                 score.map { "\(it?.score != nil ? "IMDb" : "TMDB") \($0.formatted(.number.precision(.fractionLength(1))))" }])
    }

    private func stills(_ all: [String]) -> some View {
        let w = CardSize.wide(width)
        return Shelf(tr("Stills"), items: all.map(Still.init)) { s in
            Art(url: s.id, side: w).blur(radius: veiled ? 20 : 0, opaque: true).frame(width: w, height: w * 9 / 16).clipShape(.rect(cornerRadius: Theme.card))
        }
        .accessibilityHidden(true)
    }
    private struct Still: Identifiable { let id: String }

    private func start(list: Bool) {
        let v = ref.video, r = SourcesRequest(title: ref.title, videoId: v.id, episode: v, startMs: it?.resumeMs(app))
        if list { app.showSources(r) } else { app.launch(r) }
    }
}
