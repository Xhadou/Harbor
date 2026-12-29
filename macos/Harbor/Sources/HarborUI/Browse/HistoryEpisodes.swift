import HarborKit
import SwiftUI

/// The bin at a card's corner while it is the lifted one (watchlist-card.tsx). Where nothing else
/// asks, the first press turns it into the word, and the second does it.
struct CardBin: View {
    struct Does {
        let label: String
        /// What the second press is called; nil when one is enough.
        var sure: String?
        let run: () -> Void
        init(label: String, sure: String? = nil, _ run: @escaping () -> Void) { self.label = label; self.sure = sure; self.run = run }
    }

    let does: Does
    @State private var asking = false
    @State private var over = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            guard does.sure != nil, !asking else { return does.run() }
            withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { asking = true }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "trash").font(.system(size: 11, weight: .semibold))
                if asking { Text(tr("Remove")).font(.system(size: 12, weight: .semibold)).fixedSize().transition(.opacity) }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, asking ? 10 : 0)
            .frame(minWidth: 28).frame(height: 28)
            .background(asking ? AnyShapeStyle(Theme.danger) : AnyShapeStyle(Color.black.opacity(over ? 0.85 : 0.6)), in: .capsule)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).onHover { over = $0 }.animation(Motion.quick, value: over)
        .help(asking ? does.sure ?? does.label : does.label).accessibilityLabel(asking ? does.sure ?? does.label : does.label)
    }
}

/// Reads the page's lists again; it turns for as long as that takes.
struct ReadAgainButton: View {
    let turning: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold))
                .symbolEffect(.rotate.clockwise, options: .repeat(.continuous), isActive: turning)
        }
        .buttonStyle(PillButton()).disabled(turning).help(tr("Refresh")).accessibilityLabel(tr("Refresh"))
    }
}

/// One thing watched, as a wide picture (history-episode-card.tsx): the episode's still, how much of
/// it is left, its name and the day.
struct HistoryEpisode: View {
    let model: AppModel
    let session: BrowseSession
    let entry: LibraryEntry
    let title: TitleRef
    let width: CGFloat
    let lit: Bool
    var bin: CardBin.Does?
    let open: () -> Void
    @State private var note: EpisodeNote?
    @State private var page: Meta?

    var body: some View {
        let height = width * 9 / 16
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                CardPicture(episodeStill(note?.still, sharp: true) ?? title.backdrop ?? page?.background ?? title.poster, width: width, height: height).frame(width: width, height: height)
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                if let state {
                    HStack(spacing: 5) {
                        Image(systemName: state.symbol).font(.system(size: 9, weight: .bold))
                        Text(state.text).font(.system(size: 11, weight: .medium)).monospacedDigit()
                    }
                    .foregroundStyle(.white).padding(.horizontal, 8).frame(height: 24).background(.black.opacity(0.66), in: .capsule)
                    .padding(10).padding(.bottom, entry.progress > 0 && !entry.watched ? 6 : 0)
                }
                if entry.progress > 0 {
                    Capsule().fill(.white.opacity(0.28))
                        .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(.white).frame(width: g.size.width * entry.progress) } }
                        .frame(height: 3).padding(.horizontal, 10).padding(.bottom, 6)
                }
            }
            .frame(width: width, height: height)
            .overlay {
                if lit {
                    Button(action: open) {
                        Image(systemName: "play.fill").font(.system(size: 17, weight: .bold)).foregroundStyle(.black).frame(width: 46, height: 46).background(.white, in: .circle).contentShape(Circle())
                    }
                    .buttonStyle(.plain).help(tr("Play")).accessibilityLabel(tr("Play")).transition(.opacity)
                }
            }
            .overlay(alignment: .topTrailing) { if let bin, lit { CardBin(does: bin).padding(8).transition(.opacity) } }
            .animation(Motion.quick, value: lit)
            .background(Theme.elevated)
            .clipShape(.rect(cornerRadius: Theme.cardRadius))
            .lift(lit, width: width)
            VStack(alignment: .leading, spacing: 3) {
                if let e = entry.episode {
                    Text(title.name).font(.system(size: 11, weight: .semibold)).textCase(.uppercase).tracking(1.2).foregroundStyle(Theme.inkSubtle)
                    Text([tr("S{s} E{e}", ["s": e.season, "e": e.episode]), name].compactMap { $0 }.joined(separator: " - ")).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                } else {
                    Text(title.name).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                }
                if let day { Text(day).font(Typeface.cardCaption).foregroundStyle(Theme.inkSubtle) }
            }
            .lineLimit(1)
            .contentTransition(.opacity)
            .frame(width: width, alignment: .leading)
            .belowLift(lit, width: width, height: height)
        }
        .task(id: entry) { await learn() }
    }

    private var name: String? { note?.name.flatMap { $0.isEmpty ? nil : $0 } }

    private var state: (symbol: String, text: String)? {
        if entry.watched { return ("checkmark", tr("Watched")) }
        guard let ms = entry.leftMs else { return nil }
        let minutes = max(0, Int((Double(ms) / 60_000).rounded())), h = minutes / 60, m = minutes % 60
        return ("play.fill", h == 0 ? tr("{m}m left", ["m": m]) : m == 0 ? tr("{h}h left", ["h": h]) : tr("{h}h {m}m left", ["h": h, "m": m]))
    }

    private var day: String? {
        entry.date.map { Date(timeIntervalSince1970: Double($0) / 1000).formatted(Date.FormatStyle(locale: Locale(identifier: Words.current.language)).day().month(.abbreviated).year()) }
    }

    /// The episode's own picture and name, once its card is built: from TMDB, else from the show's page.
    private func learn() async {
        guard let e = entry.episode else {
            guard title.backdrop == nil, let m = try? await model.meta(title), !Task.isCancelled else { return }
            return withAnimation(Motion.quick) { page = m }
        }
        var found: EpisodeNote?
        if let key = session.tmdbKey, let show = await session.tmdb.showId(key, Meta(id: title.id, type: "series", name: title.name)) { found = await session.episodes.season(show, e.season)[e.episode] }
        if found?.still == nil || found?.name == nil, !Task.isCancelled, let m = await model.showPages([entry.item])[entry.item.id] {
            let v = m.videos.first { $0.season == e.season && $0.episode == e.episode }
            found = EpisodeNote(name: found?.name ?? v?.name, still: found?.still ?? v?.thumbnail)
            if !Task.isCancelled { withAnimation(Motion.quick) { page = m } }
        }
        guard !Task.isCancelled, found != note else { return }
        withAnimation(Motion.quick) { note = found }
    }
}
