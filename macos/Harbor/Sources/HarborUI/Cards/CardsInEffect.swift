import HarborKit
import SwiftUI

/// Hands the cards of every page what the profile's settings make of them.
struct CardsInEffect: ViewModifier {
    let model: AppModel

    func body(content: Content) -> some View {
        let look = model.cardLook
        content
            .environment(\.cardLook, look)
            .environment(\.cardDesk, model.browse?.cards)
            .environment(\.awardIcons, model.awardIcons)
            .onChange(of: PosterShape(model.settings).scale, initial: true) { _, s in PageFit.shared.set(poster: CGFloat(s)) }
            .onChange(of: look.rules, initial: true) { model.browse?.cards.use(look.rules, wide: look.wideRules) }
            .onChange(of: look.wideRules) { model.browse?.cards.use(look.rules, wide: look.wideRules) }
    }
}
