import HarborKit
import SwiftUI

/// The match the pointer or the keys rest on in Live TV's row, once its summary is there (sports-hover-preview.tsx).
@MainActor
@Observable
final class MatchRest {
    struct Shown: Equatable { var game: SportsGame; var events: [MatchEvent]? }
    private(set) var shown: Shown?
    @ObservationIgnored private var on: String?
    @ObservationIgnored private var asking: Task<Void, Never>?

    func over(_ g: SportsGame, _ lit: Bool, _ sports: SportsModel) {
        guard lit else {
            if on == g.id { hide() }
            return
        }
        asking?.cancel()
        on = g.id
        asking = Task {
            guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            withAnimation(Motion.open) { shown = Shown(game: g, events: nil) }
            let events = await sports.feed.detail(g)?.events ?? []
            guard !Task.isCancelled else { return }
            withAnimation(Motion.open) { shown = Shown(game: g, events: events) }
        }
    }

    func hide() {
        asking?.cancel(); on = nil
        if shown != nil { withAnimation(Motion.close) { shown = nil } }
    }
}

/// Where the card stands that the row's little window belongs to.
struct MatchSpot: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// The score and the latest of a match, over its card.
struct MatchPeek: View {
    static let width: CGFloat = 300
    let shown: MatchRest.Shown

    var body: some View {
        let g = shown.game, league = SportsData.current.league(tag: g.league)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(verbatim: SportsWords.league(g)).foregroundStyle(Theme.inkMuted)
                Spacer(minLength: 8)
                Text(verbatim: g.detail.isEmpty ? tr("Upcoming") : g.detail).foregroundStyle(Theme.inkSubtle)
            }
            .font(Typeface.small.weight(.medium)).lineLimit(1)
            HStack(spacing: 0) {
                side(g.away, league)
                Text(verbatim: g.state == .pre ? tr("vs") : "\(g.away.score.isEmpty ? "0" : g.away.score) – \(g.home.score.isEmpty ? "0" : g.home.score)")
                    .font(.system(size: g.state == .pre ? 14 : 24, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink).fixedSize().padding(.horizontal, 8)
                side(g.home, league)
            }
            if let events = shown.events {
                if !events.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(Array(events.prefix(3).enumerated()), id: \.offset) { _, e in
                            HStack(spacing: 8) {
                                if !e.time.isEmpty { Text(verbatim: e.time).monospacedDigit().foregroundStyle(Theme.inkSubtle).fixedSize() }
                                Text(verbatim: e.text).foregroundStyle(Theme.inkMuted)
                            }
                            .lineLimit(1)
                        }
                        if events.count > 3 { Text(verbatim: "+\(events.count - 3) \(tr("more events"))").foregroundStyle(Theme.inkSubtle) }
                    }
                    .font(Typeface.small)
                    .transition(.opacity)
                }
            } else { ProgressView().controlSize(.small).frame(maxWidth: .infinity).transition(.opacity) }
        }
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.elevated, in: .rect(cornerRadius: Theme.panelRadius))
        .shadow(color: .black.opacity(0.55), radius: 26, y: 12)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func side(_ s: SportsSide, _ league: SportsLeague?) -> some View {
        VStack(spacing: 7) {
            SideMark(side: s, league: league, size: 40)
            Text(verbatim: s.abbr.isEmpty ? s.name : s.abbr).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Which leagues stand in the row (sports-customize-modal.tsx).
struct LiveSportsPick: View {
    let sports: SportsModel
    let room: CGSize
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<String> = []
    @State private var group = "all"

    var body: some View {
        let all = sports.data.leagues, by = Dictionary(grouping: all, by: \.group)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("sports.customize.title")).font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.ink)
                    Text(tr("sports.customize.selected", ["n": chosen.count])).font(Typeface.body).foregroundStyle(Theme.inkMuted).contentTransition(.numericText())
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }.buttonStyle(PillButton()).accessibilityLabel(tr("Close"))
            }
            .padding(24).padding(.bottom, -8)
            PillLine(picked: group) {
                SportPill(label: tr("sports.customize.all"), symbol: nil, on: group == "all") { group = "all" }.id("all")
                ForEach(sports.data.groups) { g in
                    let n = (by[g.key] ?? []).count { chosen.contains($0.key) }
                    SportPill(label: SportsWords.name(g), symbol: SportsWords.symbol(g.key), count: n == 0 ? nil : n, on: group == g.key) { group = g.key }.id(g.key)
                }
            }
            .padding(.horizontal, 24 - Theme.pageInset).padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ForEach(sports.data.groups.filter { group == "all" || $0.key == group }) { g in part(g, by[g.key] ?? []) }
                }
                .padding(.horizontal, 24).padding(.bottom, 20)
                .id(group).transition(.opacity)
            }
            HStack(spacing: 10) {
                Button(tr("sports.customize.selectAll")) { chosen = Set(all.map(\.key)) }.buttonStyle(PillButton(large: true))
                Button(tr("sports.customize.clearAll")) { chosen = [] }.buttonStyle(PillButton(large: true))
                Spacer()
                Button(tr("sports.customize.cancel")) { dismiss() }.buttonStyle(PillButton(large: true)).keyboardShortcut(.cancelAction)
                Button(tr("sports.customize.save")) { save() }.buttonStyle(PillButton(on: true, large: true)).keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24).padding(.vertical, 20)
        }
        .animation(Motion.quick, value: chosen).animation(Motion.quick, value: group)
        .frame(width: min(760, room.width - 60), height: min(640, room.height - 40))
        .background(Theme.surface)
        .onAppear { chosen = Set(sports.selected) }
    }

    private func part(_ g: SportsGroup, _ leagues: [SportsLeague]) -> some View {
        let whole = leagues.allSatisfy { chosen.contains($0.key) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: SportsWords.symbol(g.key)).font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
                Text(verbatim: SportsWords.name(g)).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                QuietButton(title: whole ? tr("sports.customize.deselectGroupAll") : tr("sports.customize.selectGroupAll")) { for l in leagues { if whole { chosen.remove(l.key) } else { chosen.insert(l.key) } } }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: 10) {
                ForEach(leagues) { l in
                    SportsPick(on: chosen.contains(l.key)) { if chosen.remove(l.key) == nil { chosen.insert(l.key) } } label: { LeagueMark(league: l, size: 24); Text(verbatim: SportsWords.name(l)) }
                }
            }
        }
    }

    private func save() {
        // In the order they are listed; what was there before keeps its place.
        let had = sports.selected.filter(chosen.contains)
        sports.choose(leagues: had + sports.data.leagues.map(\.key).filter { chosen.contains($0) && !had.contains($0) })
        dismiss()
    }
}

/// The tennis tournaments of both tours, and the draw of one (tennis-tournaments-modal.tsx).
struct TennisCupsView: View {
    let sports: SportsModel
    let room: CGSize
    @Environment(\.dismiss) private var dismiss
    @State private var cups: [TennisCup]?
    @State private var open: TennisCup?
    @State private var draw: TennisDraw?
    @State private var asked = false

    private var running: (TennisCup) -> Bool { { [now = sports.now] c in c.state == .live || (c.startMs <= now && (c.endMs == 0 || c.endMs >= now) && c.state != .post) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                if open != nil {
                    Button { go(nil) } label: { Image(systemName: "chevron.backward").font(.system(size: 11, weight: .bold)) }.buttonStyle(PillButton()).keyboardShortcut(.cancelAction).accessibilityLabel(tr("Back")).transition(.opacity)
                }
                Text(verbatim: open?.name ?? tr("Tennis tournaments")).font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.opacity)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }.buttonStyle(PillButton()).accessibilityLabel(tr("Close")).keyboardShortcut(open == nil ? .cancelAction : nil)
            }
            .padding(24)
            ZStack {
                if open != nil { drawn.transition(.opacity) } else { list.transition(.opacity) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: min(800, room.width - 60), height: min(660, room.height - 40))
        .background(Theme.surface)
        .task { let all = await sports.tennis.all() ?? []; withAnimation(Motion.quick) { cups = all } }
        .task(id: open?.id) {
            guard let c = open else { return }
            let d = await sports.tennis.draw(c)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { draw = d; asked = true }
        }
    }

    private func go(_ c: TennisCup?) { withAnimation(Motion.pick(Motion.open, reduce: sports.app.reduceMotion)) { open = c; draw = nil; asked = false } }

    @ViewBuilder private var list: some View {
        if let cups {
            if cups.isEmpty { empty(tr("No tournaments found right now.")) } else {
                let on = cups.filter(running), rest = cups.filter { !running($0) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        part(tr("Underway"), on)
                        part(tr("Upcoming"), rest.filter { $0.state != .post })
                        part(tr("Recently finished"), rest.filter { $0.state == .post })
                    }
                    .padding(.horizontal, 24).padding(.bottom, 24)
                }
            }
        } else { ProgressView() }
    }

    @ViewBuilder private func part(_ name: String, _ cups: [TennisCup]) -> some View {
        if !cups.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                heading(name)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 10)], spacing: 10) { ForEach(cups) { c in CupTile(cup: c) { go(c) } } }
            }
        }
    }

    @ViewBuilder private var drawn: some View {
        if !asked { ProgressView() } else if let draw, !draw.sections.isEmpty || !draw.champions.isEmpty {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    if !draw.champions.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            heading(tr("Defending champion"))
                            FlowRow(spacing: 8) {
                                ForEach(draw.champions, id: \.self) { c in
                                    HStack(spacing: 9) {
                                        if !c.image.isEmpty { RemoteImage(c.image, width: 28, height: 28).frame(width: 28, height: 28).background(Theme.fill).clipShape(.circle) }
                                        Text(verbatim: c.name).foregroundStyle(Theme.ink)
                                        if !c.draw.isEmpty { Text(verbatim: c.draw).foregroundStyle(Theme.inkSubtle) }
                                    }
                                    .font(.system(size: 13, weight: .medium)).padding(.leading, c.image.isEmpty ? 14 : 5).padding(.trailing, 14).frame(height: 38).background(Theme.fillWell, in: .capsule)
                                }
                            }
                        }
                    }
                    if draw.sections.isEmpty { Text(tr("The draw is not published yet.")).font(Typeface.body).foregroundStyle(Theme.inkMuted) }
                    ForEach(draw.sections, id: \.name) { s in
                        Text(verbatim: s.name).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.ink).padding(.top, 6)
                        ForEach(s.rounds, id: \.name) { r in
                            VStack(alignment: .leading, spacing: 10) {
                                heading(r.name)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 10)], spacing: 10) { ForEach(r.matches) { DrawMatch(match: $0) } }
                            }
                        }
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 24)
            }
        } else { empty(tr("The draw is not published yet.")) }
    }

    private func heading(_ s: String) -> some View { Text(verbatim: s).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted) }
    private func empty(_ s: String) -> some View { Text(verbatim: s).font(Typeface.body).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).padding(24) }
}

private struct CupTile: View {
    let cup: TennisCup
    let press: () -> Void
    @State private var over = false

    static func days(_ c: TennisCup) -> String {
        guard c.startMs > 0 else { return "" }
        func day(_ ms: Int) -> String { Date(timeIntervalSince1970: Double(ms) / 1000).formatted(.dateTime.month(.abbreviated).day().locale(SportsWords.locale)) }
        return c.endMs > 0 ? "\(day(c.startMs)) – \(day(c.endMs))" : day(c.startMs)
    }

    var body: some View {
        Button(action: press) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(verbatim: cup.tour).foregroundStyle(Theme.inkSubtle)
                    if cup.major { Text(tr("Grand Slam")).foregroundStyle(Theme.ink).padding(.horizontal, 7).frame(height: 18).background(Theme.fill, in: .capsule) }
                    if cup.state == .live { LiveBadge() }
                }
                .font(.system(size: 11, weight: .semibold)).frame(height: 18)
                Text(verbatim: cup.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                HStack(spacing: 10) {
                    Text(verbatim: Self.days(cup)).monospacedDigit().fixedSize()
                    if !cup.venue.isEmpty { HStack(spacing: 4) { Image(systemName: "mappin").font(.system(size: 10)); Text(verbatim: cup.venue) } }
                }
                .font(Typeface.small).foregroundStyle(Theme.inkMuted)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(over ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: 12)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.animation(Motion.quick, value: over)
        .accessibilityElement(children: .combine)
    }
}

private struct DrawMatch: View {
    let match: TennisDraw.Match

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if match.state == .live { LiveBadge() } else { Text(verbatim: match.detail.isEmpty ? match.state == .post ? tr("Final") : tr("Upcoming") : match.detail) }
                if !match.court.isEmpty { Text(verbatim: match.court) }
            }
            .font(Typeface.caption).foregroundStyle(Theme.inkSubtle).lineLimit(1).frame(height: 18)
            ForEach(Array(match.players.enumerated()), id: \.offset) { _, p in
                HStack(spacing: 8) {
                    HStack(spacing: -7) { ForEach(p.flags, id: \.self) { f in RemoteImage(f, width: 20, height: 14).frame(width: 20, height: 14).clipShape(.rect(cornerRadius: 2)) } }.frame(minWidth: 20, alignment: .leading)
                    Text(verbatim: p.name).font(.system(size: 13, weight: p.winner ? .semibold : .regular)).foregroundStyle(p.winner ? Theme.ink : Theme.inkMuted).lineLimit(p.flags.count > 1 ? 2 : 1)
                    Spacer(minLength: 8)
                    HStack(spacing: 0) { ForEach(Array(p.sets.enumerated()), id: \.offset) { _, s in Text(verbatim: s).frame(width: 20) } }
                        .font(.system(size: 13, weight: p.winner ? .semibold : .regular)).monospacedDigit().foregroundStyle(p.winner ? Theme.ink : Theme.inkMuted)
                }
                .frame(minHeight: 20)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.fillWell, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}
