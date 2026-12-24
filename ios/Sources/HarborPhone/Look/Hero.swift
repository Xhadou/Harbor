import HarborKit
import SwiftUI

/// Artwork to the page's top edge that melts into the page, and grows when the page is pulled down. What stands
/// on it lies at its lower edge.
struct Banner<Words: View>: View {
    let url: String?
    let height: CGFloat
    var stretches = true
    @ViewBuilder let words: () -> Words

    var body: some View {
        let height = height, stretches = stretches
        Art(url: url, side: height * 16 / 9, keeps: .top)
            .frame(height: height).frame(maxWidth: .infinity)
            .overlay {
                LinearGradient(stops: [.init(color: .black.opacity(0.4), location: 0), .init(color: .clear, location: 0.2), .init(color: .clear, location: 0.4),
                                       .init(color: .black.opacity(0.55), location: 0.68), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .visualEffect { c, g in
                let y = stretches ? max(0, g.frame(in: .scrollView(axis: .vertical)).minY) : 0
                return c.scaleEffect((height + y) / height, anchor: .bottom)
            }
            .overlay(alignment: .bottom) { words() }
    }
}

/// Home's big picture: a few titles, turned by hand, and by itself once it was left alone for a while.
struct HeroPager: View {
    let titles: [TitleRef]
    let height: CGFloat
    /// Home is in front, with nothing over it.
    let live: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var spoken
    @Environment(\.zoom) private var zoom
    @State private var at: String?
    @State private var held = false
    @State private var seen = true

    private var now: Int { titles.firstIndex { $0.id == at } ?? 0 }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(titles) { t in slide(t).containerRelativeFrame(.horizontal).id(t.id) }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging).scrollPosition(id: $at).scrollIndicators(.hidden).scrollClipDisabled()
        .frame(height: height)
        .onScrollPhaseChange { _, p in held = p == .tracking || p == .interacting || p == .decelerating }
        .onScrollVisibilityChange(threshold: 0.3) { seen = $0 }
        .overlay(alignment: .bottom) { if titles.count > 1 { dots.padding(.bottom, 2) } }
        .task(id: titles.map(\.id)) { ImageCache.shared.prefetch(titles.compactMap(\.backdrop), pixels: 1920) }
        .task(id: now) {
            guard titles.indices.contains(now) else { return }
            await app.extras.hero.learn(titles[now])
            if titles.count > 1 { await app.extras.hero.learn(titles[(now + 1) % titles.count]) }
        }
        .task(id: Turning(at: now, on: live && seen && !held && !spoken && !reduceMotion && titles.count > 1)) {
            guard live, seen, !held, !spoken, !reduceMotion, titles.count > 1, (try? await Task.sleep(for: .seconds(8))) != nil else { return }
            withAnimation(.smooth(duration: 0.8)) { at = titles[(now + 1) % titles.count].id }
        }
    }

    private struct Turning: Equatable { var at: Int, on: Bool }

    private var dots: some View {
        HStack(spacing: 7) {
            ForEach(titles.indices, id: \.self) { i in Capsule().fill(.white.opacity(i == now ? 1 : 0.35)).frame(width: i == now ? 20 : 6, height: 6) }
        }
        .animation(Motion.quick, value: now).accessibilityHidden(true)
    }

    private func slide(_ t: TitleRef) -> some View {
        let source = "hero|\(t.id)"
        return Banner(url: t.backdrop, height: height) {
            VStack(spacing: 14) {
                TitleMark(t, width: 270, height: 100)
                HeroFacts(title: t)
                if let d = t.description, !d.isEmpty { Text(d).font(.subheadline).multilineTextAlignment(.center).lineLimit(2).padding(.horizontal, 34) }
                HStack(spacing: 12) {
                    MainButton(app.playWord(t), symbol: "play.fill", wide: false) { app.playTitle(t) }
                    if let b = app.browse, !b.isKid {
                        let saved = b.isSaved(t)
                        RoundButton(saved ? "checkmark" : "plus", saved ? tr("Remove from watchlist") : tr("Add to watchlist")) { app.save(t, !saved) }
                            .sensoryFeedback(.impact(weight: .light), trigger: saved)
                    }
                }
            }
            .foregroundStyle(Theme.ink).padding(.bottom, 24)
            .scrollTransition(axis: .horizontal) { c, p in c.opacity(1 - abs(p.value) * 1.6) }
        }
        .contentShape(.rect).growsPage(source, zoom)
        .onTapGesture { Way.shared.open(t, from: source) }
        .accessibilityAction(named: tr("View details")) { Way.shared.open(t, from: source) }
    }
}

/// What it is, when and how long, on one line.
struct HeroFacts: View {
    let title: TitleRef
    @Environment(AppModel.self) private var app

    var body: some View {
        let known = app.extras.hero.facts[title.id], genres = title.genres.isEmpty ? known?.genres ?? [] : title.genres
        let words = [title.isMovie ? tr("Movie") : tr("TV show")] + heroFacts(when: known?.when ?? title.releaseInfo, length: known?.length ?? title.runtime, genres: genres.prefix(2).map(GenreNames.shown))
        Text(verbatim: words.joined(separator: " · ")).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.72)).lineLimit(1).minimumScaleFactor(0.8)
            .contentTransition(.opacity).padding(.horizontal, Theme.inset)
    }
}
