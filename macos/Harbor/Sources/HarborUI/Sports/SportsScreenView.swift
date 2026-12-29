import HarborKit
import SwiftUI

/// Sports' pages laid over it: an event, a league, a team, somebody who competes.
struct SportsScreenView: View {
    let model: AppModel
    let screen: SportsScreen
    let active: Bool

    var body: some View {
        if let sports = model.extras.sports.model {
            switch screen {
            case .event(let g, let around): EventPage(model: model, sports: sports, game: g, around: around, active: active)
            case .league(let l): LeaguePage(model: model, sports: sports, league: l, active: active)
            case .team(let t): TeamPage(model: model, sports: sports, team: t, active: active)
            case .athlete(let a, let league): AthletePage(model: model, sports: sports, athlete: a, league: league, active: active)
            case .cup(let c): CupPage(model: model, sports: sports, cup: c, active: active)
            }
        }
    }
}
