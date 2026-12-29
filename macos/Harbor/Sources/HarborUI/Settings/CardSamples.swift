import HarborKit
import SwiftUI

/// What the choices on this page make of a card, on two cards that are always there
/// (card-overlay-preview.tsx, card-badges-panel.tsx `CardScoresPreview`). The pictures are old enough to be anybody's.
struct CardSamples: View {
    let model: AppModel
    @State private var anime = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let wide = model.setting("rowCardStyle")?.string == "tv"
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 14) { marks(wide); scores(wide) }
            VStack(spacing: 14) { marks(wide); scores(wide) }
        }
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: model.cardLook)
        .animation(Motion.pick(Motion.quick, reduce: reduceMotion), value: anime)
    }

    private func marks(_ wide: Bool) -> some View {
        well(tr("Ribbon, award and bookmark preview")) {
            SampleCard(model: model, wide: wide, anime: false, award: true, scores: [])
        }
    }

    private func scores(_ wide: Bool) -> some View {
        let rules = CardRules(model.settings, wide: wide)
        return well(tr("Example scores with your settings.")) {
            Segments(options: [(false, tr("Movies")), (true, tr("Anime"))], picked: anime) { anime = $0 }
            SampleCard(model: model, wide: wide, anime: anime, award: false, scores: CardScore.several(anime ? Self.animeScores : Self.filmScores, rules: rules, anime: anime))
        }
    }

    private func well(_ words: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 14) {
            content()
            Text(words).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(18).frame(minWidth: 290, maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background(Theme.elevated, in: .rect(cornerRadius: 12))
    }

    private static let filmScores: [CardScore] = [
        .init(.imdb, 8.1), .init(.tmdb, 7.8), .init(.simkl, 81), .init(.rt, 93), .init(.audience, 92), .init(.metacritic, 88), .init(.letterboxd, 8.4), .init(.mdblist, 86), .init(.trakt, 80),
    ]
    private static let animeScores: [CardScore] = [.init(.mal, 7.4), .init(.imdb, 7.1)]
}

private struct SampleCard: View {
    let model: AppModel
    let wide: Bool
    let anime: Bool
    let award: Bool
    let scores: [CardScore]

    var body: some View {
        let look = model.cardLook, rules = wide ? look.wideRules : look.rules
        let width: CGFloat = wide ? 250 : 164, height = wide ? (width * 9 / 16).rounded() : width * 1.5
        let title = TitleRef(id: "", type: "movie", name: anime ? "Namakura Gatana" : "The General")
        let art = anime ? "namakura-gatana" : wide ? "the-general-still" : "the-general-poster"
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if let i = BundledArt.image("samples/\(art).webp") { Image(nsImage: i).resizable().scaledToFill() } else { Theme.raised }
            }
            .frame(width: width, height: height)
            .id(art).transition(.opacity)
            .overlay {
                if award {
                    CardMarks(title: title, desk: nil, rules: rules, found: .init(award: .init(type: "oscar", wins: 1, label: "Oscar")))
                } else if !look.words, !scores.isEmpty {
                    ScoreRowChip(scores: scores, shrinks: rules.shrinks, side: rules.scoresOnTop ? .topTrailing : .bottomTrailing)
                        .padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: rules.scoresOnTop ? .topTrailing : .bottomTrailing)
                }
            }
            .clipShape(.rect(cornerRadius: look.radius))
            if look.words {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title.name).font(.system(size: 15 * look.titleScale, weight: .medium)).foregroundStyle(Theme.ink)
                    Text(([anime ? "1917" : "1926"] + scores.prefix(award ? 0 : 1).map(\.caption)).joined(separator: " · ")).font(Typeface.cardCaption).foregroundStyle(Theme.inkSubtle)
                        .contentTransition(.opacity)
                }
                .lineLimit(1).frame(width: width, alignment: .leading)
            }
        }
        .allowsHitTesting(false).accessibilityElement(children: .combine)
    }
}
