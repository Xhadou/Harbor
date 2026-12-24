import HarborKit
import SwiftUI

// What a list, a strip and a grid say of an episode.

/// "8.4" with whose it is.
private struct EpisodeScore: View {
    let item: EpisodeItem

    var body: some View {
        if let s = item.score {
            HStack(spacing: 4) {
                if item.imdb { Text(verbatim: "IMDb").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white.opacity(0.75)) } else { Image(systemName: "star.fill").font(.system(size: 8.5)).foregroundStyle(.white.opacity(0.75)) }
                Text(verbatim: s.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "en_US")))).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
            }
            .padding(.horizontal, 6).frame(height: 20).background(.black.opacity(0.55), in: .rect(cornerRadius: 6))
            .accessibilityElement(children: .ignore).accessibilityLabel(item.imdb ? "IMDb" : "TMDB").accessibilityValue(s.formatted())
            .transition(.opacity)
        }
    }
}

/// "Tomorrow", "In 3 days", "In 1d 4h 20m", kept up while it is in sight.
struct EpisodeCountdown: View {
    let date: String?
    let clock: BrowseClock

    var body: some View {
        switch EpisodeDates.countdown(date, clock) {
        case nil: EmptyView()
        case .days(let n): Text(n == 1 ? tr("Tomorrow") : tr("In {n} days", ["n": n]))
        case .time:
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                if case .time(let d, let h, let m) = EpisodeDates.countdown(date, clock) {
                    Text(d > 0 ? tr("In {d}d {h}h {m}m", ["d": d, "h": h, "m": m]) : h > 0 ? tr("In {h}h {m}m", ["h": h, "m": m]) : tr("In {n} min", ["n": m])).monospacedDigit()
                }
            }
        }
    }
}

@MainActor enum EpisodeText {
    private static var locale: Locale { Locale(identifier: Words.current.language) }

    static func day(_ ms: Int) -> String {
        Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale))
    }

    static func date(_ s: String?) -> String? {
        guard let s, let ms = Optional(isoMs(s)), ms > 0 else { return nil }
        // Midnight in Greenwich stands for a day, which is the same everywhere.
        let day = s.contains("T00:00:00")
        return Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, timeZone: day ? .gmt : .current))
    }

    /// "yesterday", "3 days ago"
    static func ago(_ ms: Int) -> String { Date(timeIntervalSince1970: Double(min(ms, nowMs())) / 1000).formatted(.relative(presentation: .named).locale(locale)) }

    /// "Apr 2013 – Sep 2013", or "Oct 2026 – Current" while it runs.
    static func months(_ from: String?, _ to: String?, runs: Bool = false) -> String? {
        func month(_ s: String?) -> String? {
            guard let ms = s.map({ isoMs("\($0.prefix(10))T00:00:00.000Z") }), ms > 0 else { return nil }
            return Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.FormatStyle(locale: locale, timeZone: .gmt).month(.abbreviated).year())
        }
        guard let a = month(from) else { return nil }
        if runs { return "\(a) – \(tr("Current"))" }
        return month(to).map { $0 == a ? a : "\(a) – \($0)" } ?? a
    }

    /// "Watched · yesterday", "42% watched · 3 days ago"
    static func seen(_ e: EpisodeItem, _ title: TitleModel) -> String? {
        let at = title.seenAt(e).map(ago)
        if title.watched.contains(e.video.key) { return [tr("Watched"), at].compactMap { $0 }.joined(separator: " · ") }
        guard let p = title.part(e), p > 0.01 else { return nil }
        return [tr("{pct}% watched", ["pct": Int((p * 100).rounded())]), at].compactMap { $0 }.joined(separator: " · ")
    }

    /// What is left of one that was begun.
    static func left(_ e: EpisodeItem, _ part: Double?) -> String? {
        guard let p = part, p > 0.01, let m = e.runtime else { return nil }
        return tr("{n}m left", ["n": max(1, Int((Double(m) * (1 - p)).rounded()))])
    }
}

/// "New", "Upcoming", "Filler" beside a name.
struct EpisodeTag: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.ink).padding(.horizontal, 6).frame(height: 18).background(Theme.fill, in: .rect(cornerRadius: 5)).fixedSize()
    }
}

/// The still with its number, score, how far it was watched, and what hides it.
struct EpisodeStill: View {
    let model: AppModel
    let title: TitleModel
    let item: EpisodeItem
    let size: CGSize
    let lit: Bool
    let hides: Bool
    var minutes = false
    /// In a grid what was watched or isn't out yet steps back.
    var dims = false
    var cue = true
    var corners: CGFloat = 10

    var body: some View {
        let v = item.video, seen = title.watched.contains(v.key), part = seen ? nil : title.part(item)
        let ahead = dims && EpisodeDates.isUpcoming(v.released, model.browse?.browsing.clock ?? BrowseClock())
        ZStack {
            CardPicture(episodeStill(v.thumbnail, sharp: model.flag("hdEpisodeImages")) ?? title.ref.backdrop, width: size.width, height: size.height)
                .frame(width: size.width, height: size.height)
                .hidden(hides, radius: 14)
                .saturation(ahead ? 0.5 : 1)
                .opacity(ahead ? 0.55 : dims && seen ? (lit ? 0.75 : 0.45) : 1)
                .background(Theme.elevated)
            VStack {
                HStack { plate(Text(verbatim: "\(item.number)"), .semibold); Spacer() }
                Spacer()
                HStack(alignment: .bottom, spacing: 6) {
                    if model.flag("showEpisodeRating") { EpisodeScore(item: item) }
                    Spacer()
                    if minutes, !seen {
                        if let left = EpisodeText.left(item, part) { plate(Text(left), .semibold) } else if let m = item.runtime { plate(Text(tr("{n}m", ["n": m])), .medium).opacity(0.9) }
                    }
                    if cue {
                        Image(systemName: "play.fill").font(.system(size: 9.5, weight: .bold)).foregroundStyle(lit ? .black : .white)
                            .frame(width: 26, height: 26).background(lit ? Color.white : .black.opacity(0.55), in: .circle)
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(8)
            if let p = part, p > 0 { Rectangle().fill(Theme.accent).frame(width: size.width * CGFloat(max(p, 0.02)), height: 3).frame(width: size.width, height: size.height, alignment: .bottomLeading) }
        }
        .foregroundStyle(.white)
        .frame(width: size.width, height: size.height)
        .clipShape(.rect(cornerRadius: corners))
        .animation(Motion.quick, value: lit)
    }

    private func plate(_ words: Text, _ weight: Font.Weight) -> some View {
        words.font(.system(size: 11, weight: weight)).monospacedDigit().padding(.horizontal, 6).frame(height: 20).background(.black.opacity(0.55), in: .rect(cornerRadius: 6))
    }
}

/// What an episode offers besides playing it.
struct EpisodeDeeds {
    let play: () -> Void
    var details: (() -> Void)?
    var reviews: (() -> Void)?
}

/// In a strip or a grid.
struct EpisodeCard: View {
    let model: AppModel
    let title: TitleModel
    let item: EpisodeItem
    let width: CGFloat
    let lit: Bool
    let next: Bool
    let veiled: Bool
    let deeds: EpisodeDeeds
    var dims = false

    @MainActor static func height(_ width: CGFloat, _ model: AppModel) -> CGFloat { (width * 9 / 16).rounded() + 8 + words(model) }
    @MainActor private static func words(_ model: AppModel) -> CGFloat { CardSizes.words + (model.flag("showEpisodeDescription") ? 36 : 0) }

    var body: some View {
        let v = item.video, seen = title.watched.contains(v.key), mask = lit ? AppModel.Mask() : model.mask(watched: seen, next: next)
        let height = (width * 9 / 16).rounded(), clock = model.browse?.browsing.clock ?? BrowseClock()
        VStack(alignment: .leading, spacing: 8) {
            EpisodeStill(model: model, title: title, item: item, size: CGSize(width: width, height: height), lit: lit, hides: mask.still, minutes: true, dims: dims)
                .overlay(alignment: .topTrailing) { if lit { asides.transition(.opacity) } }
                .lift(lit, width: width)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(v.label).font(Typeface.cardTitle).foregroundStyle(Theme.ink).opacity(lit ? 1 : 0.92).hidden(mask.title, radius: 5)
                    if item.filler { EpisodeTag(tr("Filler")) }
                }
                HStack(spacing: 5) {
                    Text(verbatim: "S\(v.season) E\(v.episode)")
                    if seen { Text(verbatim: "·"); Label(tr("Watched"), systemImage: "checkmark").labelStyle(.titleAndIcon).foregroundStyle(Theme.inkMuted) }
                    else if EpisodeDates.isUpcoming(v.released, clock) { Text(verbatim: "·"); EpisodeCountdown(date: v.released, clock: clock).foregroundStyle(Theme.ink.opacity(0.86)) }
                    else if let d = EpisodeText.date(v.released) { Text(verbatim: "·"); Text(d) }
                    if !seen, EpisodeDates.isNew(v.released, clock) { Text(verbatim: "·"); Text(tr("New")).foregroundStyle(Theme.ink) }
                }
                .font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                if model.flag("showEpisodeDescription"), let o = v.overview, !o.isEmpty {
                    Text(o).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(2).multilineTextAlignment(.leading).padding(.top, 1).hidden(mask.words, radius: 5)
                }
            }
            .lineLimit(1)
            .frame(width: width, height: Self.words(model), alignment: .topLeading)
            .belowLift(lit, width: width, height: height)
        }
        .opacity(veiled ? 0.45 : 1)
    }

    /// Where the keys have come to a card: the pointer has a larger one open over it by then.
    @ViewBuilder private var asides: some View {
        if deeds.details != nil || deeds.reviews != nil || model.canDownload {
            HStack(spacing: 0) {
                if let r = deeds.reviews { EpisodeAside(symbol: "text.bubble", label: tr("Episode reviews"), size: 30, press: r) }
                if let d = deeds.details { EpisodeAside(symbol: "info.circle", label: tr("Episode details"), size: 30, press: d) }
                DownloadButton(model: model, title: title.ref, videoId: item.video.id, video: item.video, size: 30)
            }
            .background(.black.opacity(0.55), in: .capsule).padding(6)
        }
    }
}

/// In a list, with its story (series-episode-row.tsx).
struct EpisodeListRow: View {
    let model: AppModel
    let title: TitleModel
    let item: EpisodeItem
    let nav: CardNav
    let width: CGFloat
    let next: Bool
    let veiled: Bool
    let deeds: EpisodeDeeds

    var body: some View {
        let v = item.video, id = CardID(row: "episodes", item: v.id), lit = nav.lit(id).on
        let seen = title.watched.contains(v.key), clock = model.browse?.browsing.clock ?? BrowseClock()
        // Shown while the pointer or the keyboard is on it.
        let mask = lit ? AppModel.Mask() : model.mask(watched: seen, next: next)
        // Small enough beside the words in a narrow window, whatever size is asked for.
        let still = (200 * min(max(CGFloat(model.setting("episodeCardScale")?.looseDouble ?? 1), 1), 1.45)).fitted.rounded(), size = CGSize(width: still, height: (still * 0.56).rounded())
        let _ = nav.pressing(id, deeds.play)
        Button(action: deeds.play) {
            HStack(alignment: .top, spacing: CGFloat(20).fitted) {
                EpisodeStill(model: model, title: title, item: item, size: size, lit: lit, hides: mask.still).lift(lit, width: still)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(v.label).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).hidden(mask.title, radius: 5)
                        if item.filler { EpisodeTag(tr("Filler")).transition(.opacity) }
                        if EpisodeDates.isUpcoming(v.released, clock) { EpisodeTag(tr("Upcoming")) } else if !seen, EpisodeDates.isNew(v.released, clock) { EpisodeTag(tr("New")) }
                    }
                    FlowLine(spacing: 6) {
                        Text([tr("S{s} E{e}", ["s": v.season, "e": v.episode]), item.absolute.flatMap { $0 == v.episode ? nil : tr("Abs E{n}", ["n": $0]) }, item.runtime.map { tr("{n} min", ["n": $0]) }, EpisodeText.date(v.released)].compactMap { $0 }.joined(separator: " · "))
                        if let words = EpisodeText.seen(item, title) {
                            Text(verbatim: "·")
                            Group { if seen { Label(words, systemImage: "checkmark").labelStyle(.titleAndIcon) } else { Text(words) } }.foregroundStyle(Theme.inkMuted)
                        }
                    }
                    .font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                    EpisodeCountdown(date: v.released, clock: clock).font(Typeface.small.weight(.medium)).foregroundStyle(Theme.ink.opacity(0.86))
                    if let o = v.overview, !o.isEmpty, model.flag("showEpisodeDescription") {
                        Text(o).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).lineLimit(2).multilineTextAlignment(.leading).padding(.top, 2).hidden(mask.words, radius: 5)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 2) {
                    // Too narrow for all of them: these two are in the right-click menu as well.
                    if width >= 720 {
                        if let r = deeds.reviews { EpisodeAside(symbol: "text.bubble", label: tr("Episode reviews"), shown: lit, press: r) }
                        if let d = deeds.details { EpisodeAside(symbol: "info.circle", label: tr("Episode details"), shown: lit, press: d) }
                    }
                    DownloadButton(model: model, title: title.ref, videoId: v.id, video: v, shown: lit)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 16).padding(.vertical, CGFloat(18).fitted)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.raised.opacity(lit ? 0.6 : 0)))
            .opacity(veiled ? 0.45 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { nav.hover(id, $0) }
        .id(id.key)
        .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
    }
}

/// A round button beside an episode.
struct EpisodeAside: View {
    let symbol: String
    let label: String
    var size: CGFloat = 38
    var shown = true
    let press: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: press) { Image(systemName: symbol).font(.system(size: size * 0.4, weight: .medium)).frame(width: size, height: size).contentShape(Circle()) }
            .buttonStyle(.plain).foregroundStyle(Theme.ink)
            .background { Circle().fill(over ? Theme.fill : .clear) }
            .onHover { over = $0 }
            .opacity(shown || over ? 1 : 0)
            .animation(Motion.quick, value: shown).animation(Motion.quick, value: over)
            .help(label).accessibilityLabel(label)
    }
}
