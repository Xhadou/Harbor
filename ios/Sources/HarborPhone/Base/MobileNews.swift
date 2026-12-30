import HarborKit
import SwiftUI

/// Says how the month's mobile data stands to the viewer's limit: once when most of it is used, and once when it is reached.
@MainActor
enum MobileNews {
    static func used(_ u: UsageDesk) -> String {
        tr("You have used {used} of {limit} mobile data this month.", ["used": DownloadWords.size(u.mobile), "limit": DownloadWords.gigabytes(u.limit.gigabytes ?? 0)])
    }

    static func words(_ state: MobileLimit.State, _ u: UsageDesk) -> String? {
        switch state {
        case .near: used(u)
        case .over: ([tr("Your mobile data limit is reached")] + (u.limit.then == .smaller ? [tr("Harbor picks smaller sources until next month.")] : [])).joined(separator: "\n")
        case .off, .fine: nil
        }
    }

    /// Only to a grown-up who looks: till then it is kept.
    static func tell(_ app: AppModel, player: PlayerModel? = FilmKeeper.shared.model) {
        let u = app.extras.usage
        guard u.mayBeSeen, app.phase == .main, let state = u.news(), let words = words(state, u) else { return }
        guard let player, !player.closed else { return app.say(words, "antenna.radiowaves.left.and.right") }
        // The question over the film says it already.
        if player.prompt != .mobile { player.tools.tell(words) }
    }
}

struct TellsOfMobileData: ViewModifier {
    let app: AppModel
    @Environment(\.scenePhase) private var scene

    private struct Standing: Equatable { let state: MobileLimit.State, month: Substring, who: String?, front: Bool }

    func body(content: Content) -> some View {
        let u = app.extras.usage
        content.onChange(of: Standing(state: u.limitState, month: u.today.prefix(7), who: app.phase == .main ? app.active?.syncId : nil, front: scene == .active), initial: true) { _, now in
            if now.front { MobileNews.tell(app) }
        }
    }
}
