import HarborKit
import SwiftUI

/// "in 3h 20m", counting down; nothing once it is out (airing-countdown.tsx).
struct AiringIn: View {
    let at: Int
    var dot = true

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { t in
            let left = Double(at) / 1000 - t.date.timeIntervalSince1970
            if left > 0 { Text((dot ? " · " : "") + tr("in {time}", ["time": AiringBanner.span(left)])).monospacedDigit().foregroundStyle(Theme.ink.opacity(0.86)).lineLimit(1) }
        }
    }

    static func isAhead(_ at: Int?) -> Bool { at.map { Double($0) / 1000 > Date().timeIntervalSince1970 } ?? false }
}

/// Film, show or anime, each in a colour of its own (calendar-chip.tsx).
struct KindMark: View {
    let release: Release
    /// Room for the colour alone.
    var short = false

    var body: some View {
        if short { Circle().fill(tone).frame(width: 6, height: 6).accessibilityLabel(Self.word(release)) } else {
            Text(Self.word(release)).font(.system(size: 9.5, weight: .bold)).textCase(.uppercase).tracking(0.8).foregroundStyle(tone).fixedSize()
                .padding(.horizontal, 5).padding(.vertical, 1.5).background(tone.opacity(0.18), in: .rect(cornerRadius: 4))
        }
    }

    private var tone: Color { release.isAnime ? Color(hex: 0xFECDD3) : release.isMovie ? Color(hex: 0xFDE68A) : Color(hex: 0xBFDBFE) }
    static func word(_ r: Release) -> String { r.isAnime ? tr("Anime") : r.isMovie ? tr("Movie") : tr("TV") }
}

/// "★ 8.2"
struct ReleaseScore: View {
    let release: Release
    var body: some View {
        if let s = release.score {
            HStack(spacing: 4) {
                Image(systemName: "star.fill").font(.system(size: 9.5)).foregroundStyle(Color(hex: 0xFCD34D))
                Text(s.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: Words.current.language)))).font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkMuted)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The entry of the month the pointer rests on, told about in a card beside it.
@MainActor
@Observable
final class CalendarPeek {
    struct Open: Equatable { var release: Release; var rect: CGRect }
    private(set) var open: Open?
    @ObservationIgnored private var waiting: Task<Void, Never>?

    func enter(_ r: Release, at rect: @escaping () -> CGRect?) {
        waiting?.cancel()
        waiting = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(self?.open == nil ? 180 : 60))) != nil, let self, let rect = rect(), rect.width > 0 else { return }
            withAnimation(Motion.quick) { open = Open(release: r, rect: rect) }
        }
    }

    func leave(_ r: Release? = nil) {
        waiting?.cancel()
        guard open != nil else { return }
        // On to the next entry it changes; away from all of them it goes.
        waiting = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(90))) != nil else { return }
            withAnimation(Motion.quick) { self?.open = nil }
        }
    }

    func close() {
        waiting?.cancel()
        if open != nil { withAnimation(Motion.quick) { open = nil } }
    }
}

/// Holds that card over the month, inside the window.
struct CalendarPeekLayer: View {
    let peek: CalendarPeek
    let large: Bool
    let marks: Bool
    @State private var tall: CGFloat = 220
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        GeometryReader { g in
            if let open = peek.open {
                let at = g.frame(in: .global), w: CGFloat = large ? 380 : 320
                let after = open.rect.maxX + 10 - at.minX, before = open.rect.minX - w - 10 - at.minX
                let fits = direction == .leftToRight ? after + w <= at.width - 12 : before < 12
                PeekedRelease(release: open.release, large: large, marks: marks)
                    .environment(\.layoutDirection, direction)
                    .frame(width: w)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
                    .offset(x: max(12, min(fits ? after : before, at.width - w - 12)), y: max(16, min(open.rect.midY - tall / 2 - at.minY, at.height - tall - 16)))
                    .id(open.release.id + open.release.date)
                    .transition(.opacity)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PeekedRelease: View {
    let release: Release
    let large: Bool
    let marks: Bool

    var body: some View {
        let w: CGFloat = large ? 120 : 80
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                CardPicture(release.title.poster, width: w, height: w * 1.5).frame(width: w, height: w * 1.5).background(Theme.elevated).clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 5) {
                    if marks { KindMark(release: release) }
                    Text(release.title.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(3)
                    if let e = [ReleaseRow.number(release), release.episodeTitle].compactMap({ $0 }).joined(separator: " · ").nilIfBlank { Text(e).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineLimit(2) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text([Days.weekday(release.date) ?? release.date, release.at.map(Days.time)].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(Theme.inkMuted)
                        if let at = release.at, AiringIn.isAhead(at) { AiringIn(at: at, dot: false) }
                    }
                    .font(Typeface.small)
                    ReleaseScore(release: release)
                }
                Spacer(minLength: 0)
            }
            if let story = release.title.description?.nilIfBlank { Text(story).font(.system(size: 12.5)).lineSpacing(2).foregroundStyle(Theme.inkMuted).lineLimit(4) }
        }
        .multilineTextAlignment(.leading)
        .padding(16)
        .background(Theme.raised, in: .rect(cornerRadius: 16))
        .shadow(color: .black.opacity(0.6), radius: 26, y: 12)
        .preferredColorScheme(.dark)
    }
}

/// The calendars there are, each saying what it is when pointed at (source-switcher.tsx).
struct SourceMenu: View {
    @Binding var value: CalendarSource

    var body: some View {
        PanelMenu {
            ForEach(CalendarSource.allCases, id: \.self) { s in PanelChoice(CalendarNames.shown(s.label), on: value == s) { value = s }.help(CalendarNames.shown(Self.about(s))) }
        } label: { MenuPill(text: CalendarNames.shown(value.label)) }
            .buttonStyle(.plain).fixedSize()
            .help(CalendarNames.shown(Self.about(value)))
            .accessibilityLabel(tr("Source")).accessibilityValue(CalendarNames.shown(value.label)).accessibilityHint(CalendarNames.shown(Self.about(value)))
    }

    static func about(_ s: CalendarSource) -> String {
        switch s {
        case .library: trKey("Upcoming episodes and movies from your saved shows")
        case .all: trKey("Everything releasing this month from TMDB")
        case .trakt: trKey("Upcoming episodes and movies from your Trakt watchlist")
        case .anticipated: trKey("The most anticipated upcoming releases on Trakt")
        case .simkl: trKey("Upcoming episodes and movies from your Simkl watching and plan-to-watch lists")
        case .premieres: trKey("New shows and anime premiering this month, from Simkl")
        case .anime: trKey("Anime episodes airing this month, sub or dub")
        case .custom: trKey("Build your own feed from actors, directors, and Trakt lists")
        }
    }
}

/// Why a month has nothing in it (empty-states.tsx).
struct QuietMonth: View {
    let calendar: CalendarModel
    let nothingSaved: Bool

    var body: some View {
        let w = words
        PageNote(symbol: "calendar", title: w.0, text: w.1)
    }

    private var words: (String, String) {
        // There is something, but not for what was picked.
        if !calendar.releases.isEmpty {
            if calendar.onlySaved, calendar.source != .library, calendar.count(.all) == 0 { return (tr("Nothing this month"), tr("Nothing from your library lands this month. Toggle Watchlist off to see all releases.")) }
            let kind = switch calendar.kind { case .movie: tr("movies"); case .tv: tr("TV"); case .anime, .all: tr("anime") }
            return (tr("Nothing this month"), tr("No {kind} releases this month. Try a different filter.", ["kind": kind]))
        }
        switch calendar.source {
        case .library where nothingSaved: return (tr("Nothing from your library this month"), tr("Save shows and films to your library and their dates show up here."))
        case .library: return (tr("Nothing from your library this month"), tr("Your saved shows have no episodes scheduled for this month. Switch to All upcoming to browse the full release calendar."))
        case .trakt: return (tr("Nothing on Trakt this month"), tr("Trakt has no upcoming releases for your watchlist this month. Past months and dates more than six months out aren't covered by Trakt's calendar feed."))
        case .anticipated: return (tr("Nothing anticipated this month"), tr("None of Trakt's most-anticipated upcoming releases land in this month. Try a different month."))
        case .simkl: return (tr("Nothing on Simkl this month"), tr("Your Simkl plan-to-watch list has no episodes airing this month. Switch to All upcoming to browse everything."))
        case .premieres: return (tr("No Simkl premieres this month"), tr("Simkl lists no new shows or anime premiering this month. Try a different month."))
        case .anime where calendar.dubbed: return (tr("No dubbed episodes this month"), tr("The dub schedule has no episodes releasing this month. Try a different month."))
        case .anime: return (tr("Nothing airing this month"), tr("AniList has no anime episodes scheduled to air this month. Try a different month."))
        case .all, .custom: return (tr("Nothing this month"), tr("TMDB has no notable releases for this month and region."))
        }
    }
}
