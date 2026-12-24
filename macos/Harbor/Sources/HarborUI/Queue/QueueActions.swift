import HarborKit
import SwiftUI

extension AppModel {
    /// The pages the queue is on: its button in the corner, and its lines in the cards' menus (use-queue-surface.ts).
    var queueBelongs: Bool {
        switch pages.last?.page {
        case nil: [.home, .discover, .movies, .shows, .anime, .catalogs].contains(place)
        case .title?, .episode?: true
        default: false
        }
    }
}
