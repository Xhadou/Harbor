import HarborKit
import SwiftUI

extension AccountNotice {
    var symbol: String {
        switch kind { case .friendAccepted, .friendRequest: "person.badge.plus"; case .collection: "square.stack"; case .badge: "rosette"; default: "bubble.left" }
    }

    /// What it says in short, and the rest.
    var said: (title: String, text: String?) {
        let lines = text.split(separator: "\n", maxSplits: 1).map(String.init), rest = lines.count > 1 ? lines[1] : nil
        guard kind == .badge else { return (lines.first ?? tr("Notification"), rest) }
        guard let badge else { return (lines.first ?? tr("New badge unlocked"), rest) }
        return (lines.first ?? tr("You earned the {name} badge", ["name": badge]), rest ?? tr("Congrats! Tap to view your badges."))
    }
}
