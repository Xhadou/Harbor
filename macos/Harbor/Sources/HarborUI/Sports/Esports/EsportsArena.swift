import AppKit
import HarborKit
import SwiftUI

/// What of the esports schedules is shown.
struct ArenaFilter: Equatable {
    enum Part: Hashable { case matches, results, channels }
    var title: Esports.Title?
    var part = Part.matches
    var text = ""

    /// The matches of the picked part, tournament by tournament, in the order they are played.
    func groups(_ feeds: [Esports.Feed], now: Int) -> [Group] {
        let q = text.trimmingCharacters(in: .whitespaces).lowercased(), done = part == .results
        let all = Esports.current(feeds.filter { title == nil || $0.title == title }.flatMap { f in f.matches.filter { $0.state != .live || !f.failed } }, now: now)
        var order: [String] = [], by: [String: [Esports.Match]] = [:]
        for m in all where (m.state == .post) == done {
            guard q.isEmpty || "\(m.teams.map(\.name).joined(separator: " ")) \(m.event.name) \(m.title.info()?.name ?? "")".lowercased().contains(q) else { continue }
            let key = "\(m.title.rawValue):\(m.event.id)"
            if by[key] == nil { order.append(key) }
            by[key, default: []].append(m)
        }
        return order.map { Group(id: $0, matches: by[$0]!) }
    }
    struct Group: Identifiable, Equatable { var id: String; var matches: [Esports.Match] }
}

/// Esports (esports-hub.tsx): the titles, their matches and results by tournament, and the official channels.
struct EsportsArena: View {
    let sports: SportsModel
    let nav: CardNav
    @Binding var filter: ArenaFilter
    var searching: FocusState<Bool>.Binding
    let width: CGFloat

    static let line: CGFloat = 62, head: CGFloat = 46
    static func lines(_ s: SportsModel, _ f: ArenaFilter) -> [CardNav.Line] {
        f.part == .channels ? [] : f.groups(s.esports, now: s.now).map { g in .init(row: "e:\(g.id)", items: g.matches.map(\.id), columns: 1) }
    }

    var body: some View {
        let titles = sports.data.esports.filter { t in sports.esportsTitles.contains { $0.rawValue == t.id } }
        VStack(alignment: .leading, spacing: 18) {
            PillLine {
                SportPill(label: tr("All games"), symbol: "gamecontroller", on: filter.title == nil) { pick { $0.title = nil } }
                ForEach(titles) { t in
                    let mine = Esports.Title(rawValue: t.id)
                    Button { pick { $0.title = mine } } label: {
                        HStack(spacing: 8) { GameMark(title: t, width: 46, height: 17, plain: filter.title == mine); Text(verbatim: t.shortName) }
                    }
                    .buttonStyle(PillButton(on: filter.title == mine, large: true)).accessibilityAddTraits(filter.title == mine ? .isSelected : [])
                }
            }
            .accessibilityElement(children: .contain).accessibilityLabel(tr("Filter by game"))
            HStack(spacing: 10) {
                PillPicker([(ArenaFilter.Part.matches, tr("Matches")), (.results, tr("Results")), (.channels, tr("Official channels"))], value: Binding(get: { filter.part }, set: { p in pick { $0.part = p } }))
                if filter.part != .channels {
                    PageSearchField(prompt: tr("Find a team or tournament"), text: $filter.text, focus: searching).frame(maxWidth: 260)
                        .onSubmit { searching.wrappedValue = false }
                        .onExitCommand { if filter.text.isEmpty { searching.wrappedValue = false } else { filter.text = "" } }
                        .transition(.opacity)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.pageInset)
            if filter.part == .channels { channels(titles).transition(.opacity) } else { matches.transition(.opacity) }
            Text(tr("Logos belong to their owners. Coverage and regional viewing availability vary.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).padding(.horizontal, Theme.pageInset)
        }
        .animation(Motion.quick, value: filter)
    }

    private func pick(_ change: (inout ArenaFilter) -> Void) { var f = filter; change(&f); filter = f }

    @ViewBuilder private var matches: some View {
        let groups = filter.groups(sports.esports, now: sports.now), asked = sports.esports.filter { filter.title == nil || $0.title == filter.title }
        if asked.contains(where: { $0.failed || $0.partial }), !sports.askingEsports, !groups.isEmpty {
            HStack(spacing: 12) {
                Text(tr("Some schedules are unavailable")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                Button(tr("Retry"), action: sports.refresh).buttonStyle(PillButton())
            }
            .padding(.horizontal, Theme.pageInset)
        }
        if groups.isEmpty {
            if sports.askingEsports {
                VStack(spacing: 8) { ForEach(0..<5, id: \.self) { _ in RoundedRectangle(cornerRadius: 10).fill(Theme.elevated.opacity(0.5)).frame(height: Self.line - 8) } }.padding(.horizontal, Theme.pageInset).accessibilityHidden(true)
            } else { nothing(failed: asked.contains { $0.failed }) }
        }
        ForEach(groups) { g in
            RowSlot(id: "e:\(g.id)", height: Self.head + CGFloat(g.matches.count) * Self.line, first: g.id == groups.first?.id) { block(g) }
        }
    }

    private func nothing(failed: Bool) -> some View {
        let title = failed ? tr("Match schedules could not be loaded.") : filter.part == .results ? tr("No recent results were supplied by this feed.") : tr("No matches in the current schedule.")
        let again: (title: String, run: () -> Void)? = failed ? (title: tr("Retry"), run: { sports.refresh() }) : nil
        return PageNote(symbol: "gamecontroller", title: title, text: tr("Coverage varies by league. Streams depend on your available sources."), action: again)
    }

    private func block(_ g: ArenaFilter.Group) -> some View {
        let m = g.matches[0], title = m.title.info(sports.data)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if m.event.logo?.isEmpty == false || title == nil { SportsMark([m.event.logo], size: 24) { Image(systemName: "gamecontroller").font(.system(size: 13)).foregroundStyle(Theme.inkSubtle) } }
                else if let title { GameMark(title: title, width: 54, height: 20).foregroundStyle(Theme.ink) }
                Text(verbatim: m.event.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(verbatim: title?.shortName ?? "").font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                Spacer(minLength: 0)
            }
            .lineLimit(1).frame(height: Self.head)
            ForEach(g.matches) { m in
                CardButton(id: CardID(row: "e:\(g.id)", item: m.id), nav: nav, press: { rect in sports.open(m.game, from: rect) }) { lit in EsportsLine(sports: sports, match: m, narrow: width < 720, lit: lit) }
                    .frame(height: Self.line)
                    .contextMenu {
                        GameMenu(sports: sports, game: m.game)
                        if m.state != .post { ForEach(m.streams.prefix(4)) { s in Button(tr("Watch broadcast") + " · " + s.title, systemImage: "play.tv") { EsportsLinks.open(s.url) } } }
                    }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .frame(width: width)
    }

    private func channels(_ titles: [SportsData.EsportsTitle]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: min(300, width - Theme.pageInset * 2)), spacing: 16, alignment: .top)], alignment: .leading, spacing: 16) {
            ForEach(titles.filter { filter.title == nil || filter.title?.rawValue == $0.id }) { t in
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        GameMark(title: t, width: 72, height: 30).foregroundStyle(Theme.ink)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: t.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                            Text(tr("Official channels")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                        }
                        .lineLimit(1)
                    }
                    Flow(spacing: 8) {
                        ForEach(t.broadcasts ?? [], id: \.url) { b in Button { EsportsLinks.open(b.url) } label: { Label { Text(verbatim: b.title) } icon: { Image(systemName: "play.tv") } }.buttonStyle(PillButton()) }
                        if let u = t.officialUrl { Button { EsportsLinks.open(u) } label: { Label(tr("Official schedule"), systemImage: "arrow.up.forward.square") }.buttonStyle(PillButton()) }
                    }
                }
                .slab()
            }
        }
        .padding(.horizontal, Theme.pageInset)
    }
}

/// One match: when, both teams with their maps won, and its stage.
struct EsportsLine: View {
    let sports: SportsModel
    let match: Esports.Match
    let narrow: Bool
    let lit: Bool

    var body: some View {
        let m = match
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                switch m.state {
                case .live: HStack(spacing: 6) { Circle().fill(Theme.danger).frame(width: 6, height: 6); Text(tr("Live")).foregroundStyle(Theme.ink) }
                case .post: Text(tr("Final")).foregroundStyle(Theme.inkMuted)
                case .pre: Text(verbatim: sports.days.clock(m.startMs, locale: SportsWords.locale)).foregroundStyle(Theme.ink)
                }
                Text(verbatim: m.state == .live ? m.bestOf.map { tr("Best of {count}", ["count": $0]) } ?? "" : sports.days.format(m.startMs, "EEE d MMM", SportsWords.locale)).font(Typeface.caption).foregroundStyle(Theme.inkSubtle)
            }
            .font(.system(size: 13, weight: .medium)).monospacedDigit()
            .frame(width: narrow ? 74 : 108, alignment: .leading)
            VStack(alignment: .leading, spacing: 5) { ForEach(Array(m.teams.enumerated()), id: \.offset) { _, t in team(t) } }
            Spacer(minLength: 8)
            if !narrow {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(verbatim: m.event.stage ?? "").foregroundStyle(Theme.inkMuted)
                    if m.state != .live, let b = m.bestOf { Text(tr("Best of {count}", ["count": b])).foregroundStyle(Theme.inkSubtle) }
                }
                .font(Typeface.small)
            }
            Image(systemName: "chevron.forward").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.inkSubtle)
        }
        .lineLimit(1)
        .padding(.horizontal, 12).frame(maxHeight: .infinity)
        .background(Theme.raised.opacity(lit ? 0.7 : 0), in: .rect(cornerRadius: 12))
        .padding(.horizontal, -12)
        .contentShape(Rectangle())
        .animation(Motion.quick, value: lit)
        .accessibilityElement(children: .combine)
    }

    private func team(_ t: Esports.Team) -> some View {
        let lost = match.state == .post && t.winner != true && match.teams.contains { $0.winner == true }
        return HStack(spacing: 9) {
            SportsMark([t.logo], size: 20) { Image(systemName: "shield").font(.system(size: 12)).foregroundStyle(Theme.inkSubtle) }
            Text(verbatim: t.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(lost ? Theme.inkMuted : Theme.ink)
            if match.state != .pre, let s = t.score { Text(verbatim: "\(s)").font(.system(size: 14, weight: .bold)).monospacedDigit().foregroundStyle(lost ? Theme.inkMuted : Theme.ink) }
        }
    }
}

@MainActor
enum EsportsLinks {
    static func open(_ s: String) { if let u = URL(string: s), u.scheme == "https" { NSWorkspace.shared.open(u) } }
}
