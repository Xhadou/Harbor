import AppKit
import HarborKit
import SwiftUI

/// What of the esports schedules is shown.
struct ArenaFilter: Equatable {
    enum Part: Hashable { case matches, results, teams, channels }
    var title: Esports.Title?
    var part = Part.matches
    var text = ""
    /// One tournament, by title and number.
    var cup: String?
    /// One day, "20261223".
    var day: String?
    /// How many teams of one game.
    var limit = 48

    var teams: Int { title == nil && text.isEmpty ? 12 : limit }
    var isSet: Bool { !text.isEmpty || cup != nil || day != nil }
    mutating func clear() { text = ""; cup = nil; day = nil; limit = 48 }
    @MainActor func titles(_ s: SportsModel) -> [Esports.Title] { s.data.esports.compactMap { Esports.Title(rawValue: $0.id) }.filter { title == nil ? s.esportsTitles.contains($0) : $0 == title } }

    /// The matches of the picked part, tournament by tournament, in the order they are played.
    @MainActor func groups(_ s: SportsModel) -> [Group] {
        let q = text.trimmingCharacters(in: .whitespaces).lowercased()
        return all(s).compactMap { g in
            guard cup == nil || g.id == cup else { return nil }
            let found = g.matches.filter { m in
                (day == nil || s.days.stamp(m.startMs) == day) && (q.isEmpty || "\(m.teams.map(\.name).joined(separator: " ")) \(m.event.name) \(m.title.info()?.name ?? "")".lowercased().contains(q))
            }
            return found.isEmpty ? nil : Group(id: g.id, matches: found)
        }
    }
    /// Before anything is looked for.
    @MainActor func all(_ s: SportsModel) -> [Group] {
        let titles = Set(titles(s)), done = part == .results
        var order: [String] = [], by: [String: [Esports.Match]] = [:]
        for m in Esports.current(s.esports.filter { titles.contains($0.title) }.flatMap({ f in f.matches.filter { $0.state != .live || !f.failed } }), now: s.now) where (m.state == .post) == done {
            let key = "\(m.title.rawValue):\(m.event.id)"
            if by[key] == nil { order.append(key) }
            by[key, default: []].append(m)
        }
        return order.map { Group(id: $0, matches: by[$0]!) }
    }
    struct Group: Identifiable, Equatable { var id: String; var matches: [Esports.Match] }
}

/// Esports (esports-hub.tsx): the titles, their tournaments, matches and results, their teams, and the official channels.
struct EsportsArena: View {
    let sports: SportsModel
    let nav: CardNav
    @Binding var filter: ArenaFilter
    var searching: FocusState<Bool>.Binding
    let width: CGFloat
    let sizes: CardSizes

    static let line: CGFloat = 62, head: CGFloat = 46
    @MainActor static func lines(_ s: SportsModel, _ f: ArenaFilter, width: CGFloat) -> [CardNav.Line] {
        switch f.part {
        case .channels: return []
        case .teams: return EsportsTeams.lines(s, f, width: width)
        case .matches, .results:
            let games = f.groups(s).map { g in CardNav.Line(row: "e:\(g.id)", items: g.matches.map(\.id), columns: 1) }
            guard f.part == .matches else { return games }
            return [.init(row: CupRow.row, items: f.isSet ? [] : CupRow.items(s, f.titles(s)).map(\.id))] + games + [.init(row: KnownTeams.row, items: known(s, f) ? KnownTeams.squads(s).map(\.id) : [])]
        }
    }
    @MainActor private static func known(_ s: SportsModel, _ f: ArenaFilter) -> Bool { f.part == .matches && !f.isSet && f.titles(s).contains(.dota2) }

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
            controls.padding(.horizontal, Theme.pageInset)
            if filter.part == .matches, !filter.isSet { CupRow(sports: sports, nav: nav, items: CupRow.items(sports, filter.titles(sports)), sizes: sizes).padding(.vertical, 10) }
            if filter.part == .channels { channels(titles).transition(.opacity) } else if filter.part == .teams { EsportsTeams(sports: sports, nav: nav, filter: $filter, width: width).transition(.opacity) } else { matches.transition(.opacity) }
            if Self.known(sports, filter) { KnownTeams(sports: sports, nav: nav) { pick { $0.title = .dota2; $0.part = .teams } }.padding(.top, 18) }
            Text(tr("Logos belong to their owners. Coverage and regional viewing availability vary.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).padding(.horizontal, Theme.pageInset)
        }
        .animation(Motion.quick, value: filter)
        .task(id: Asked(titles: filter.titles(sports), teams: filter.part == .teams)) {
            // The ranking is only of use among the teams.
            if filter.part == .teams || filter.part == .matches { await sports.askTeams(filter.titles(sports).filter { $0 == .dota2 || filter.part == .teams }) }
        }
    }
    private struct Asked: Equatable { var titles: [Esports.Title], teams: Bool }

    /// Another game or part starts without what was looked for in the last one.
    private func pick(_ change: (inout ArenaFilter) -> Void) { var f = filter; change(&f); if f != filter { f.clear() }; filter = f }

    private var controls: some View {
        let wide = width > 900, games = filter.part == .matches || filter.part == .results
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ScrollView(.horizontal) {
                    PillPicker([(ArenaFilter.Part.matches, tr("Matches")), (.results, tr("Results")), (.teams, tr("Teams")), (.channels, tr("Official channels"))], value: Binding(get: { filter.part }, set: { p in pick { $0.part = p } }))
                }
                .scrollIndicators(.never)
                if wide, filter.part != .channels { search.frame(width: 260) }
            }
            if games || (!wide && filter.part != .channels) {
                HStack(spacing: 8) {
                    if !wide { search.frame(maxWidth: 260) }
                    if games {
                        let cups = filter.all(sports)
                        if cups.count > 1 {
                            ChoiceMenu(title: tr("All tournaments"), none: tr("All tournaments"), options: cups.map { ($0.id, Self.short($0.matches[0].event.name)) }, value: $filter.cup).accessibilityLabel(tr("Filter by tournament"))
                        }
                        DayPill(sports: sports, day: $filter.day)
                        if filter.isSet { Button(tr("Clear filters")) { filter.clear() }.buttonStyle(PillButton()).lineLimit(1).transition(.opacity) }
                    }
                    Spacer(minLength: 0)
                }
                .transition(.opacity)
            }
        }
    }
    private static func short(_ s: String) -> String { s.count > 32 ? s.prefix(31) + "…" : s }

    private var search: some View {
        PageSearchField(prompt: filter.part == .teams ? tr("Find a team") : tr("Find a team or tournament"), text: $filter.text, focus: searching)
            .onSubmit { searching.wrappedValue = false }
            .onExitCommand { if filter.text.isEmpty { searching.wrappedValue = false } else { filter.text = "" } }
    }

    @ViewBuilder private var matches: some View {
        let groups = filter.groups(sports), titles = filter.titles(sports), asked = sports.esports.filter { titles.contains($0.title) }
        if asked.contains(where: { $0.failed || $0.partial }), !sports.askingEsports, !groups.isEmpty {
            HStack(spacing: 12) {
                Text(tr("Some schedules are unavailable")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                Button(tr("Retry"), action: sports.refresh).buttonStyle(PillButton())
            }
            .padding(.horizontal, Theme.pageInset)
        }
        if groups.isEmpty {
            if filter.isSet {
                PageNote(symbol: "calendar", title: tr("No matches for these filters"), text: tr("Try another team, tournament or date."), action: (tr("Clear filters"), { filter.clear() }))
            } else if sports.askingEsports {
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

/// A day out of a calendar, or none.
private struct DayPill: View {
    @Bindable var sports: SportsModel
    @Binding var day: String?

    var body: some View {
        HStack(spacing: 4) {
            Button { sports.choosesDay = true } label: {
                HStack(spacing: 7) { Image(systemName: "calendar"); if let day { Text(verbatim: sports.days.format(sports.days.start(of: day) + 12 * 3_600_000, "EEE d MMM", SportsWords.locale)).lineLimit(1) } }
            }
            .buttonStyle(PillButton(on: day != nil)).help(tr("Choose date")).accessibilityLabel(tr("Choose date"))
            .popover(isPresented: $sports.choosesDay, arrowEdge: .bottom) {
                DatePicker("", selection: Binding(get: { Days.date(isoDay(day ?? sports.today)) ?? Date() }, set: { d in sports.choosesDay = false; day = sports.days.stamp(Int(d.timeIntervalSince1970 * 1000)) }), displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden().tint(Theme.ink).environment(\.locale, SportsWords.locale).padding(14)
            }
            if day != nil { Button { day = nil } label: { Image(systemName: "xmark") }.buttonStyle(PillButton()).help(tr("Clear date filter")).accessibilityLabel(tr("Clear date filter")).transition(.opacity) }
        }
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
