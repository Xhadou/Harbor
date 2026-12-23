import HarborKit
import Observation
import SwiftUI

/// The profile's watching added up, and what its top titles have in common once they are looked up.
@MainActor
@Observable
private final class StatsModel {
    private(set) var stats: WatchStats?
    private(set) var fromTrakt = false
    private(set) var ready = false
    private(set) var posters: [String: String] = [:]
    private(set) var genres: [WatchStats.Counted] = []
    private(set) var people: [WatchStats.Counted] = []

    func load(_ model: AppModel, _ session: BrowseSession) async {
        guard !ready else { return }
        if session.libraryState != .ready { await session.loadLibrary() }
        let names = Dictionary(session.library.saved.flatMap { e in e.ids.map { ($0, e.item.name) } }) { a, _ in a }
        let local = WatchEvent.local(history: session.library.history, marks: await model.vault.watchedTimes(session.profile.syncId), names: names)
        let (events, trakt) = await session.lists.lists.watchEvents(local: local)
        let sum = await Task.detached { WatchStats.of(events) }.value
        guard !Task.isCancelled else { return }
        withAnimation(Motion.quick) { stats = sum; fromTrakt = trakt; ready = true }
        let art = Dictionary((session.library.history + session.library.saved).compactMap { e in e.item.poster.map { (e.id, $0) } }) { a, _ in a }
        posters = art
        guard let top = sum?.top, !top.isEmpty else { return }
        var found: [String: Meta] = [:]
        await withTaskGroup(of: (String, Meta?).self) { group in
            for t in top { group.addTask { (t.id, try? await model.meta(TitleRef(t, poster: art[t.id]))) } }
            for await (id, m) in group { if let m { found[id] = m; if posters[id] == nil, let p = m.poster { withAnimation(Motion.quick) { posters[id] = p } } } }
        }
        guard !Task.isCancelled else { return }
        let faces = WatchStats.faces(top.compactMap { t in found[t.id].map { (t, $0) } })
        withAnimation(Motion.quick) { genres = faces.genres; people = faces.people }
    }
}

private extension TitleRef {
    init(_ t: WatchStats.Title, poster: String?) { self.init(Meta(id: t.id, type: t.kind == .movie ? "movie" : "series", name: t.name, poster: poster)) }
}

/// Stats: the year's hours, what they went to and when (wrapped.tsx).
struct StatsScreen: View {
    let model: AppModel
    let session: BrowseSession
    let active: Bool
    @State private var data = StatsModel()
    @State private var nav = CardNav()
    @FocusState private var focused: Bool

    private var top: [WatchStats.Title] { Array((data.stats?.top ?? []).prefix(10)) }

    var body: some View {
        UnderPage(model: model, nav: nav, active: active, focused: $focused, lines: { [.init(row: "top", items: top.map(\.id), columns: 1)] }) { sizes in
            PageHeading(title: tr("Stats"), under: true)
            Group {
                if let s = data.stats {
                    let wide = sizes.available - Theme.pageInset * 2 >= 760
                    VStack(alignment: .leading, spacing: 20) {
                        total(s)
                        if wide {
                            HStack(alignment: .top, spacing: 20) { highlights(s); split(s) }.fixedSize(horizontal: false, vertical: true)
                            HStack(alignment: .top, spacing: 20) {
                                titles
                                if !data.genres.isEmpty || !data.people.isEmpty { VStack(spacing: 20) { people; genres }.fixedSize(horizontal: false, vertical: true).transition(.opacity) }
                            }
                        } else { highlights(s); split(s); titles; people; genres }
                        year(s, cell: ((sizes.available - Theme.pageInset * 2 - 48 - 51 * 4) / 52).rounded(.down))
                    }
                    .transition(.opacity)
                } else if data.ready {
                    PageNote(symbol: "chart.bar", title: tr("Nothing to show yet"), text: tr("Connect Trakt or Simkl, or start watching, and your stats will build themselves."))
                } else {
                    VStack(spacing: 20) { ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: Theme.panelRadius).fill(Theme.surface).frame(height: 160) } }.transition(.opacity)
                }
            }
            .padding(.horizontal, data.ready && data.stats == nil ? 0 : Theme.pageInset)
            .padding(.top, 26)
        }
        .task { await data.load(model, session) }
    }

    // MARK: Cards

    private func card(_ label: String?, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if let label { Text(label).font(Typeface.heading).foregroundStyle(Theme.ink) }
            content()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.panelRadius))
    }

    private func total(_ s: WatchStats) -> some View {
        card(nil) {
            FlowLine(spacing: 40) {
                figure(s.hours, tr("hours watched"), 60)
                figure(s.titles, tr("titles"), 40)
                figure(s.plays, tr("plays"), 40)
            }
            if !data.fromTrakt {
                Text(tr("Estimated from your local history. Connect Trakt or Simkl for the full picture.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func figure(_ n: Int, _ unit: String, _ size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(n, format: .number.locale(Self.locale)).font(.system(size: size, weight: .semibold)).foregroundStyle(Theme.ink).frame(height: 64, alignment: .bottom)
            Text(unit).font(Typeface.body).foregroundStyle(Theme.inkMuted)
        }
        .accessibilityElement(children: .combine)
    }

    private func highlights(_ s: WatchStats) -> some View {
        card(tr("Highlights")) {
            let v = Self.viewer(s)
            fact("sparkles", v.name, v.text)
            if s.longest.count > 1 { fact("flame", tr("Longest binge"), tr("{n} in a day", ["n": s.longest.count]) + " · " + Self.date(s.longest.day)) }
            if let f = s.first { fact("calendar.badge.clock", tr("Where it started"), f.title) }
        }
    }

    private func fact(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink).frame(width: 36, height: 36).background(Theme.fillWell, in: .rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(text).font(Typeface.body).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func split(_ s: WatchStats) -> some View {
        card(tr("What you watched")) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 18) {
                part("film", tr("Movies"), s.movies, s.plays, Color(hex: 0x38BDF8))
                part("tv", tr("Series"), s.series, s.plays, Color(hex: 0xA78BFA))
                part("sparkles.tv", tr("Anime"), s.anime, s.plays, Color(hex: 0x34D399))
            }
        }
    }

    private func part(_ symbol: String, _ name: String, _ n: Int, _ all: Int, _ colour: Color) -> some View {
        GridRow {
            Label { Text(name).font(.system(size: 14)) } icon: { Image(systemName: symbol).frame(width: 20) }.foregroundStyle(Theme.inkMuted).fixedSize()
            bar(Double(n) / Double(max(all, 1)), colour, 10)
            Text(verbatim: "\(n)").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink).gridColumnAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private func bar(_ share: Double, _ colour: Color, _ height: CGFloat) -> some View {
        Capsule().fill(Theme.fillWell).frame(height: height)
            .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(colour).frame(width: share > 0 ? max(height, g.size.width * share) : 0) } }
            .accessibilityHidden(true)
    }

    private var titles: some View {
        card(tr("Top titles")) {
            VStack(spacing: 2) {
                ForEach(Array(top.enumerated()), id: \.element.id) { i, t in
                    CardButton(id: CardID(row: "top", item: t.id), nav: nav, press: { rect in
                        model.open(TitleRef(t, poster: data.posters[t.id]), from: rect.map { PageOrigin(rect: $0, art: nil) })
                    }) { lit in
                        HStack(spacing: 14) {
                            Text(verbatim: "\(i + 1)").font(.system(size: 15, weight: .medium)).monospacedDigit().foregroundStyle(Theme.inkSubtle).frame(width: 22, alignment: .trailing)
                            RemoteImage(data.posters[t.id], width: 36, height: 54).frame(width: 36, height: 54).background(Theme.elevated).clipShape(.rect(cornerRadius: 6))
                            Text(t.name).font(.system(size: 15)).foregroundStyle(Theme.ink).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(verbatim: "\(t.count)").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.inkMuted)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(lit ? Theme.fill : .clear, in: .rect(cornerRadius: 10))
                        .animation(Motion.quick, value: lit)
                    }
                }
            }
            .padding(.horizontal, -10)
            .id("top")
        }
    }

    @ViewBuilder private var people: some View {
        if !data.people.isEmpty {
            card(tr("People you watch")) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 20, alignment: .leading)], alignment: .leading, spacing: 14) {
                    ForEach(data.people) { p in
                        HStack(spacing: 12) {
                            Text(verbatim: Self.initials(p.name)).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted).frame(width: 42, height: 42).background(Theme.fillWell, in: .circle).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(p.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                                Text(tr("{n} titles", ["n": p.count])).font(Typeface.small).foregroundStyle(Theme.inkMuted)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder private var genres: some View {
        if let most = data.genres.first?.count {
            card(tr("Top genres")) {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                    ForEach(data.genres) { g in
                        GridRow {
                            Text(Words.current.text(g.name)).font(.system(size: 14)).foregroundStyle(Theme.ink).lineLimit(1).fixedSize()
                            bar(Double(g.count) / Double(max(most, 1)), Theme.ink.opacity(0.75), 8)
                        }
                    }
                }
            }
            .transition(.opacity)
        }
    }

    private func year(_ s: WatchStats, cell: CGFloat) -> some View {
        let cell = min(max(cell, 11), 20), weeks = s.weeks(), most = s.days.values.max() ?? 1
        return card(tr("Your watch year")) {
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(weeks.indices, id: \.self) { w in
                        VStack(spacing: 4) {
                            ForEach(weeks[w], id: \.day) { d in
                                RoundedRectangle(cornerRadius: 3).fill(Theme.ink.opacity(Self.shade(d.count, most))).frame(width: cell, height: cell)
                                    .help(d.count > 0 ? "\(Self.date(d.day)): \(d.count)" : "")
                            }
                        }
                    }
                }
            }
            .scrollIndicators(.never)
            // The newest weeks are the ones seen where the year doesn't fit.
            .defaultScrollAnchor(.trailing, for: .initialOffset)
            .accessibilityElement(children: .ignore).accessibilityLabel(tr("Your watch year"))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Words

    private static func shade(_ n: Int, _ most: Int) -> Double {
        if n == 0 { return 0.06 }
        let r = Double(n) / Double(max(most, 1))
        return r > 0.75 ? 0.95 : r > 0.5 ? 0.7 : r > 0.25 ? 0.48 : 0.28
    }

    private static var locale: Locale { Locale(identifier: Words.current.language) }

    private static func date(_ day: String) -> String {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, let d = Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return day }
        return d.formatted(Date.FormatStyle(locale: locale).day().month(.abbreviated))
    }

    private static func initials(_ name: String) -> String {
        let p = name.split(separator: " ")
        return [p.first, p.count > 1 ? p.last : nil].compactMap { $0?.first.map(String.init) }.joined().uppercased()
    }

    private static func viewer(_ s: WatchStats) -> (name: String, text: String) {
        switch s.viewer {
        case .anime: (tr("The Anime Devotee"), tr("Over half your year was anime. Respect the grind."))
        case .binger: (tr("The Binger"), tr("You once tore through {n} in a single day.", ["n": s.longest.count]))
        case .films: (tr("The Film Buff"), tr("Movies are your natural habitat."))
        case .series: (tr("The Series Slayer"), tr("You live one episode at a time."))
        case .explorer: (tr("The Explorer"), tr("You cast a wide net across everything."))
        case .balanced: (tr("The Well-Rounded"), tr("A little of everything, all year long."))
        }
    }
}
