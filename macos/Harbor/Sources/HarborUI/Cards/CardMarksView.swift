import HarborKit
import SwiftUI

extension CardStatus {
    @MainActor var words: String {
        switch self {
        case .new: tr("New")
        case .inCinema: tr("In Cinema")
        case .rerun(let year): year.map { "\(tr("Rerun")) · \($0)" } ?? tr("Rerun")
        }
    }
}

/// A short word on a picture (card-status-chip).
struct CardChip: View {
    let text: String
    var award: CardAward?

    var body: some View {
        HStack(spacing: 4) {
            if let award { AwardIcon(type: award.type, size: 11) }
            Text(verbatim: text).font(.system(size: 9.5, weight: .bold)).tracking(0.5).textCase(.uppercase).lineLimit(1)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 6).frame(height: 18)
        .background(Theme.canvas.opacity(0.95), in: .rect(cornerRadius: 6))
    }
}

/// A card's scores in one line, each behind its service's mark (card-score-stack.tsx).
struct ScoreRowChip: View {
    let scores: [CardScore]
    let shrinks: Bool
    let side: UnitPoint

    var body: some View {
        let k = shrinks ? CGFloat(CardScore.shrink(scores.count)) : 1
        HStack(spacing: 5 * k) {
            ForEach(Array(scores.enumerated()), id: \.element.source) { i, s in
                if i > 0 { Text(verbatim: "·").opacity(0.3) }
                HStack(spacing: 3 * k) {
                    if let mark = TitleScore.Source(rawValue: s.source.rawValue) { ScoreMark(source: mark, height: 11 * k) }
                    Text(verbatim: s.number).monospacedDigit()
                }
            }
        }
        .font(.system(size: 10.5 * k, weight: .semibold)).lineLimit(1)
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 6).frame(height: 20 * k)
        .background(Theme.canvas.opacity(0.95), in: .rect(cornerRadius: 6))
        .fixedSize()
        .accessibilityElement(children: .ignore).accessibilityLabel(scores.map(\.caption).joined(separator: ", "))
    }
}

/// The prize in the middle of the picture's edge (award-tab.tsx).
struct AwardTabMark: View {
    let award: CardAward

    var body: some View {
        HStack(spacing: 4) {
            AwardIcon(type: award.type, size: 12)
            Text(verbatim: award.label).font(.system(size: 10.5, weight: .bold)).lineLimit(1)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 9).frame(height: 21)
        .background(Theme.canvas.opacity(0.92), in: .capsule)
    }
}

/// A prize's mark: the profile's own picture for it where there is one, else the app's.
struct AwardIcon: View {
    let type: String
    let size: CGFloat
    @Environment(\.awardIcons) private var icons

    var body: some View {
        if let own = icons?.image(type) {
            Image(nsImage: own).resizable().aspectRatio(contentMode: .fit).frame(width: size, height: size)
        } else if let logo = icons?.logo(type), let i = BundledArt.image("awards/\(logo)") {
            Image(nsImage: i).resizable().aspectRatio(contentMode: .fit).frame(width: size, height: size)
        } else {
            Image(systemName: "trophy.fill").font(.system(size: size * 0.8))
        }
    }
}

/// "TOP 10" hanging from the poster's upper edge (top-ten-ribbon.tsx).
struct TopTenRibbon: View {
    var body: some View {
        VStack(spacing: -1) {
            Text(verbatim: "TOP").font(.system(size: 8, weight: .heavy))
            Text(verbatim: "10").font(.system(size: 14, weight: .black))
        }
        .foregroundStyle(.white)
        .frame(width: 27, height: 33)
        .background(Color(hex: 0xC4252B), in: UnevenRoundedRectangle(bottomLeadingRadius: 5, bottomTrailingRadius: 5))
        .accessibilityElement(children: .ignore).accessibilityLabel(tr("Top 10"))
    }
}

/// Everything a poster says on its picture besides its place in a list. At most one badge, and
/// each of the rest only in its own corner.
struct CardMarks: View {
    let title: TitleRef
    /// Nil on the sample in Settings, of which everything is said.
    let desk: CardDesk?
    let rules: CardRules
    let found: CardDesk.Found?
    /// The place in a list has the first corner.
    var numbered = false
    /// Room for what stands at the first corner, where the badges go under it.
    var low: CGFloat = 0
    /// The tick alone, on a card without words.
    var tick = false
    var scores: [CardScore] = []

    var body: some View {
        let ribbon = rules.ribbon.flatMap { desk?.isTop(title) ?? true ? $0 : nil }
        let badge = CardBadge.one(status: desk.flatMap { $0.status(title) }, award: found?.award, dub: found?.dub == true, rules: rules)
        let saved = rules.bookmark != nil && desk?.isSaved(title) ?? true
        ZStack {
            Color.clear
            top(both: (saved || rules.scoresOnTop && !scores.isEmpty) && (badge != nil || ribbon != nil), leading: VStack(alignment: .leading, spacing: 0) {
                if ribbon == .left { TopTenRibbon().padding(.leading, 8) }
                if !numbered, let badge { chip(badge).padding(.leading, 8).padding(.top, ribbon == .left ? 6 : 8) }
                if saved, rules.bookmark == .topStart { bookmark.padding(.leading, 8).padding(.top, 8) }
            }
            .padding(.top, low), trailing: VStack(alignment: .trailing, spacing: 0) {
                if ribbon == .right { TopTenRibbon().padding(.trailing, 8) }
                if numbered, let badge { chip(badge).padding(.trailing, 8).padding(.top, ribbon == .right ? 6 : 8) }
                if saved, rules.bookmark == .topEnd { bookmark.padding(.trailing, 8).padding(.top, 8) }
                if !scores.isEmpty, rules.scoresOnTop { ScoreRowChip(scores: scores, shrinks: rules.shrinks, side: .topTrailing).padding(.trailing, 8).padding(.top, 8) }
            })
            HStack(alignment: .bottom, spacing: 6) {
                if saved, rules.bookmark == .bottomStart { bookmark }
                if rules.onDisk, desk?.onDisk(title) == true {
                    Image(systemName: "internaldrive.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.ink)
                        .frame(width: 22, height: 22).background(Theme.canvas.opacity(0.95), in: .circle)
                        .help(tr("In your local library")).accessibilityLabel(tr("In your local library"))
                }
                Spacer(minLength: 0)
                if !scores.isEmpty, !rules.scoresOnTop { ScoreRowChip(scores: scores, shrinks: rules.shrinks, side: .bottomTrailing) }
                if tick {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 24, height: 24).background(.black.opacity(0.6), in: .circle).accessibilityLabel(tr("Watched"))
                }
                if saved, rules.bookmark == .bottomEnd { bookmark }
            }
            .padding(8).frame(maxHeight: .infinity, alignment: .bottom)
            if rules.award == .tabs, let a = found?.award {
                AwardTabMark(award: a)
                    .padding(rules.tab == .top ? .top : .bottom, rules.tab == .above ? 28 : 6)
                    .frame(maxHeight: .infinity, alignment: rules.tab == .top ? .top : .bottom)
            }
        }
        .transition(.opacity)
        .allowsHitTesting(false)
    }

    /// The two upper corners; on a card too narrow for both, one under the other.
    private func top(both: Bool, leading: some View, trailing: some View) -> some View {
        let side = HStack(alignment: .top, spacing: 4) { leading; Spacer(minLength: 0); trailing }
        return Group {
            if both {
                ViewThatFits(in: .horizontal) {
                    side
                    VStack(spacing: -4) {
                        leading.frame(maxWidth: .infinity, alignment: .leading)
                        trailing.frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            } else { side }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private func chip(_ b: CardBadge) -> some View {
        switch b {
        case .status(let s): CardChip(text: s.words)
        case .award(let a): CardChip(text: a.label, award: a)
        case .dub: CardChip(text: tr("Dubbed"))
        }
    }

    private var bookmark: some View {
        Image(systemName: "bookmark.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.ink)
            .frame(width: 24, height: 24).background(Theme.canvas.opacity(0.95), in: .circle)
            .help(tr("In your watchlist")).accessibilityLabel(tr("In watchlist"))
    }
}

extension View {
    /// Asks for what a card says of its title once it has stayed in view a moment, so a fast scroll asks for nothing.
    func learns(_ title: TitleRef, from desk: CardDesk?, then: @escaping (CardDesk.Found) -> Void) -> some View { modifier(LearnsMarks(title: title, desk: desk, then: then)) }
}

private struct LearnsMarks: ViewModifier {
    let title: TitleRef
    let desk: CardDesk?
    let then: (CardDesk.Found) -> Void
    private struct Ask: Equatable { var id: String; var turn: Int? }

    func body(content: Content) -> some View {
        content.task(id: Ask(id: title.id, turn: desk?.turn)) {
            guard let desk else { return }
            if let f = desk.found(title) { return then(f) }
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
            let f = await desk.learn(title)
            guard !Task.isCancelled else { return }
            // While something moves the badge waits.
            await CardNav.rest(within: .seconds(1))
            withAnimation(Motion.quick) { then(f) }
        }
    }
}
