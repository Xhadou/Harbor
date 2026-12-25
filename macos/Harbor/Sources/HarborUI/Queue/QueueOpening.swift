import HarborKit
import SwiftUI

extension QueueDesk {
    func open(_ list: List = .queue) {
        self.list = list
        app.desk.ask(corner: true) { [app] close in QueuePanel(model: app, close: close) }
    }

    func askClear() {
        let desk = app.desk
        desk.ask { [self] close in
            ConfirmDialog(title: tr("Clear your queue?"), text: tr("All items will be removed from your queue. Downloaded files will not be deleted."), action: tr("Clear your queue"), danger: true, dismiss: tr("Cancel"),
                          go: { [self] in change { $0.clear() } }, close: close)
        }
    }
}

extension AppModel {
    /// The menu bar's way in.
    public var hasQueue: Bool { active != nil && !extras.lineup.isEmpty && desk.dialog == nil }
    public func openQueue() { extras.lineup.open(!extras.lineup.state.items.isEmpty ? .queue : extras.lineup.state.shows.isEmpty ? .history : .shows) }
}
