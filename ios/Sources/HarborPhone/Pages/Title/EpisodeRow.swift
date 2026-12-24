import HarborKit
import SwiftUI

/// What is said of an episode, wherever it stands: worked out once for its card and its row.
struct EpisodeFacts: Equatable {
    var still: String?
    var name: String
    var line: String
    var story: String?
    /// How much of it was seen.
    var part: Double?
    /// The picture gives something away that hasn't been watched.
    var veiled = false

    /// One nobody keeps track of here, as the player lists them.
    @MainActor init(_ v: Video, title: TitleRef, minutes: Int? = nil, watched: Bool = false, part: Double? = nil, now: Bool = false) {
        still = v.thumbnail ?? title.backdrop
        name = Self.named(v, v.episode)
        self.part = watched ? nil : part
        story = v.overview?.nilIfBlank
        line = now ? tr("Now playing") : EpisodeWords.line(seen: watched, left: nil, ahead: Self.ahead(v, BrowseClock()), minutes: minutes.map { tr("{n} min", ["n": $0]) }, date: EpisodeText.date(v.released))
    }

    @MainActor init(_ e: EpisodeItem, in t: TitleModel, next: Bool, _ app: AppModel) {
        let v = e.video, seen = t.watched.contains(v.key), mask = app.mask(watched: seen, next: next), share = t.part(e)
        still = episodeStill(v.thumbnail, sharp: app.flag("hdEpisodeImages")) ?? t.ref.backdrop
        name = mask.title ? tr("Episode {n}", ["n": e.number]) : Self.named(v, e.number)
        part = share
        story = mask.words || !app.flag("showEpisodeDescription") ? nil : v.overview?.nilIfBlank
        veiled = mask.still
        let score = app.flag("showEpisodeRating") ? e.score.map { "★ \($0.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "en_US"))))" } : nil
        line = TitleLine.joined([e.filler ? tr("Filler") : nil,
                                 EpisodeWords.line(seen: seen, left: EpisodeText.left(e, share), ahead: Self.ahead(v, app.browse?.browsing.clock ?? BrowseClock()),
                                                   minutes: e.runtime.map { tr("{n} min", ["n": $0]) }, date: EpisodeText.date(v.released)), score])
    }

    /// "4. Cold Harbor", or "Episode 4" where it has no name.
    @MainActor private static func named(_ v: Video, _ n: Int) -> String {
        guard let t = v.title?.nilIfBlank, t != "Episode \(n)" else { return tr("Episode {n}", ["n": n]) }
        return "\(n). \(t)"
    }

    @MainActor private static func ahead(_ v: Video, _ clock: BrowseClock) -> String? {
        guard let d = EpisodeDates.away(v.released, clock), d > 0 else { return nil }
        return d == 1 ? tr("Tomorrow") : d < 14 ? tr("In {n} days", ["n": d]) : EpisodeText.date(v.released)
    }
}

/// An episode's picture, with how far it was seen.
struct EpisodeStill: View {
    let facts: EpisodeFacts
    let width: CGFloat

    var body: some View {
        Art(url: facts.still, side: width).blur(radius: facts.veiled ? 22 : 0, opaque: true)
            .overlay { if facts.still == nil { Theme.elevated.overlay { Image(systemName: "play.rectangle").font(.title2).foregroundStyle(Theme.inkSubtle) } } }
            .overlay(alignment: .bottom) {
                if let p = facts.part {
                    Capsule().fill(.white.opacity(0.35)).frame(height: 4)
                        .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(.white).frame(width: max(4, g.size.width * p)) } }
                        .padding(.horizontal, 10).padding(.bottom, 10).transition(.opacity)
                }
            }
            .frame(width: width, height: (width * 9 / 16).rounded())
            .clipShape(.rect(cornerRadius: width < 200 ? 10 : Theme.card))
    }
}

/// A wide card in a season's row.
struct EpisodeCard<Deeds: View>: View {
    let facts: EpisodeFacts
    let width: CGFloat
    /// What the episode's page grows out of.
    let grows: String
    let play: () -> Void
    @ViewBuilder let deeds: () -> Deeds
    @Environment(\.zoom) private var zoom

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: play) { EpisodeStill(facts: facts, width: width).contentShape(.contextMenuPreview, .rect(cornerRadius: Theme.card)).growsPage(grows, zoom) }
                .buttonStyle(.sinks).contextMenu { deeds() }
                .accessibilityLabel(facts.name).accessibilityValue(facts.line).accessibilityHint(tr("Play Episode"))
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(facts.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(facts.line).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(1).contentTransition(.opacity)
                }
                .frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
                Menu { deeds() } label: { Image(systemName: "ellipsis").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.inkMuted).frame(width: 44, height: 44, alignment: .trailing).contentShape(.rect) }
                    .padding(.vertical, -4)
                    .accessibilityLabel(tr("More actions"))
            }
            Text(facts.story ?? " ").font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(3, reservesSpace: true).padding(.top, -4).accessibilityHidden(facts.story == nil)
        }
        .frame(width: width)
    }
}

/// An episode in a list: its still, its name and what matters of it now.
struct EpisodeRow: View {
    let facts: EpisodeFacts
    @Environment(\.dynamicTypeSize) private var type

    init(facts: EpisodeFacts) { self.facts = facts }

    init(video: Video, title: TitleRef, minutes: Int? = nil, watched: Bool = false, part: Double? = nil, now: Bool = false) {
        facts = EpisodeFacts(video, title: title, minutes: minutes, watched: watched, part: part, now: now)
    }

    var body: some View {
        let shape = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        shape {
            EpisodeStill(facts: facts, width: 128)
            VStack(alignment: .leading, spacing: 3) {
                Text(facts.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                Text(facts.line).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(.rect).accessibilityElement(children: .combine)
    }
}
