import HarborKit
import SwiftUI

struct HomePage: View {
    @Bindable var model: PhoneModel
    @State private var path: [Opened] = []
    @Namespace private var cards

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { g in
                let wide = g.size.width, top = g.safeAreaInsets.top
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 30) {
                        if !model.home.hero.isEmpty { Hero(titles: model.home.hero, width: wide, height: min(wide * 1.32, 620), cards: cards) } else { Color.clear.frame(height: top + 56) }
                        if !model.home.continueWatching.isEmpty { going(wide) }
                        ForEach(model.home.rows) { row in
                            Shelf(title: row.title) {
                                ForEach(row.items) { t in poster(t, in: row.id, wide) }
                            }
                        }
                        if model.home.isEmpty { empty }
                    }
                    .padding(.bottom, 40)
                }
                .ignoresSafeArea(edges: .top).scrollIndicators(.hidden)
                .refreshable { await model.refreshAccount(); await model.loadHome() }
            }
            .background(Theme.canvas)
            .overlay(alignment: .topTrailing) { me }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Opened.self) { o in
                TitlePage(model: model, ref: o.title).navigationTransition(.zoom(sourceID: o.id, in: cards))
            }
        }
        .task {
            guard let id = model.environment["HARBOR_DEV_OPEN"] else { return }
            // Test runs: "title:tt0903747", or "play:tt…" to begin it.
            for _ in 0..<60 where model.addons.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
            let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return }
            if let c = model.home.continueWatching.first(where: { $0.title.id == parts[1] }), parts[0] == "resume" { return resume(c) }
            let known = model.home.rows.flatMap(\.items).first { $0.id == parts[1] }
            path = [Opened(title: known ?? TitleRef(id: parts[1], type: "movie", name: parts[1]), from: "")]
        }
    }

    private var me: some View {
        Menu {
            Button(tr("Switch profile"), systemImage: "person.2") { model.switchProfile() }
            Button(tr("Sign out"), systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { Task { await model.signOut() } }
        } label: {
            if let p = model.active { Face(profile: p, size: 36).padding(5).glassEffect(.regular.interactive(), in: .circle) }
        }
        .padding(.trailing, 16).padding(.top, 4).accessibilityLabel(model.active?.name ?? "")
    }

    private func going(_ wide: CGFloat) -> some View {
        let w = CardFit.wide(wide)
        return Shelf(title: tr("Continue Watching")) {
            ForEach(model.home.continueWatching) { c in
                Button { resume(c) } label: { ContinueCard(item: c, width: w) }
                    .buttonStyle(Pressed())
                    .contextMenu { Button(tr("Open details"), systemImage: "info.circle") { path.append(Opened(title: c.title, from: "continue")) } }
                    .matchedTransitionSource(id: Opened(title: c.title, from: "continue").id, in: cards)
            }
        }
    }

    private func resume(_ c: ContinueItem) {
        model.playing = Playing(title: c.title, videoId: c.videoId, startMs: c.offsetMs > 0 ? c.offsetMs : nil)
    }

    private func poster(_ t: TitleRef, in row: String, _ wide: CGFloat) -> some View {
        let w = CardFit.poster(wide), here = Opened(title: t, from: row)
        return NavigationLink(value: here) {
            Picture(url: t.poster, side: w * 1.5) { Text(t.name).font(.system(size: 13, weight: .medium)).multilineTextAlignment(.center).padding(8) }
                .frame(width: w, height: w * 1.5).background(Theme.elevated).clipShape(.rect(cornerRadius: Theme.cardRadius))
                .matchedTransitionSource(id: here.id, in: cards) { $0.clipShape(.rect(cornerRadius: Theme.cardRadius)) }
        }
        .buttonStyle(Pressed()).accessibilityLabel(t.name)
    }

    @ViewBuilder private var empty: some View {
        if model.loading {
            ProgressView().controlSize(.large).frame(maxWidth: .infinity).padding(.top, 220)
        } else {
            VStack(spacing: 16) {
                Text(tr("Something went wrong. Try again.")).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
                Button(tr("Try again")) { Task { await model.refreshAccount(); await model.loadHome() } }.buttonStyle(.glass)
            }
            .frame(maxWidth: .infinity).padding(.top, 200).padding(.horizontal, 40)
        }
    }
}

/// Cards sized from the screen, so part of the next always says the row goes on.
enum CardFit {
    static func poster(_ w: CGFloat) -> CGFloat { let n = max(3, (w / 170).rounded(.down)); return (w - Theme.inset - Theme.gap * n) / (n + 0.28) }
    static func wide(_ w: CGFloat) -> CGFloat { min(300, (w - Theme.inset - Theme.gap) / 1.36) }
}

/// A title's page, and the row it was pressed in: one title can stand in two, and its page grows out of the one that was.
struct Opened: Hashable, Identifiable {
    let title: TitleRef
    let from: String
    var id: String { "\(from)|\(title.id)" }
}

struct Shelf<Cards: View>: View {
    let title: String
    @ViewBuilder let cards: () -> Cards
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 20, weight: .bold)).padding(.horizontal, Theme.inset).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Theme.gap) { cards() }.scrollTargetLayout().padding(.horizontal, Theme.inset)
            }
            .scrollIndicators(.hidden).scrollClipDisabled()
        }
    }
}

/// The first titles of the first row, a page each.
private struct Hero: View {
    let titles: [TitleRef]
    let width: CGFloat, height: CGFloat
    let cards: Namespace.ID
    @State private var at: String?

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(titles) { t in
                    let here = Opened(title: t, from: "hero")
                    NavigationLink(value: here) { page(t) }.buttonStyle(Pressed(scale: 0.985)).id(t.id).matchedTransitionSource(id: here.id, in: cards)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging).scrollPosition(id: $at).scrollIndicators(.hidden).frame(height: height)
        .overlay(alignment: .bottom) {
            HStack(spacing: 6) {
                ForEach(titles) { t in
                    let on = t.id == (at ?? titles.first?.id)
                    Capsule().fill(Theme.ink.opacity(on ? 0.95 : 0.3)).frame(width: on ? 18 : 6, height: 6)
                }
            }
            .animation(Motion.press, value: at).padding(.bottom, 2).accessibilityHidden(true)
        }
    }

    private func page(_ t: TitleRef) -> some View {
        Picture(t.wide, or: t.backdrop, side: height * 1.4)
            .frame(width: width, height: height).clipped()
            .overlay { LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0), .init(color: .clear, location: 0.2), .init(color: .clear, location: 0.45), .init(color: Theme.canvas, location: 1)], startPoint: .top, endPoint: .bottom) }
            .overlay(alignment: .bottom) {
                VStack(spacing: 10) {
                    TitleMark(title: t, width: width * 0.62, height: 90)
                    let facts = [t.releaseInfo, t.genres.first.map { tr($0) }].compactMap { $0 }.joined(separator: " · ")
                    if !facts.isEmpty { Text(facts).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.inkMuted) }
                }
                .padding(.bottom, 26)
            }
            .contentShape(Rectangle())
    }
}

struct ContinueCard: View {
    let item: ContinueItem
    let width: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picture(url: item.title.backdrop, side: width) { Text(item.title.name).padding(10) }
                .frame(width: width, height: width * 9 / 16).background(Theme.elevated)
                .overlay { LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom) }
                .overlay(alignment: .bottom) { if item.progress > 0 { Progress(share: item.progress).padding(10) } }
                .clipShape(.rect(cornerRadius: Theme.cardRadius))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title.name).font(.system(size: 15, weight: .medium)).lineLimit(1)
                Text(caption).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).lineLimit(1)
            }
        }
        .frame(width: width, alignment: .leading).accessibilityElement(children: .combine)
    }

    private var caption: String {
        var parts: [String] = []
        if !item.title.isMovie, let s = item.season, let e = item.episode, s > 0 || e > 0 { parts.append(tr("S{s} E{e}", ["s": s, "e": e])) }
        let left = Int((Double(item.durationMs - item.offsetMs) / 60_000).rounded()), h = left / 60, m = left % 60
        if item.offsetMs > 0, left > 0 {
            parts.append(h == 0 ? tr("{m}m left", ["m": m]) : m == 0 ? tr("{h}h left", ["h": h]) : tr("{h}h {m}m left", ["h": h, "m": m]))
        } else if item.upNext == true { parts.append(tr("Up Next")) }
        return parts.joined(separator: " · ")
    }
}

struct Progress: View {
    let share: Double
    var body: some View {
        Capsule().fill(.white.opacity(0.3)).frame(height: 4)
            .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(.white).frame(width: max(4, g.size.width * share)) } }.accessibilityHidden(true)
    }
}
