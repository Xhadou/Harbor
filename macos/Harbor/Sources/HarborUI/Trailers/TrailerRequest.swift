import HarborEngine
import HarborKit
import HarborPlayer
import SwiftUI

/// The trailer asked for with its button, over the whole window.
struct TrailerRequest: Equatable {
    var title: TitleRef
    var ids: [String]
    /// The button it grows out of, in the window.
    var origin: CGRect?
    /// A clip that isn't a trailer: where it is published, and the page of its publisher's own player.
    var address: String?
    var page: String?
}

extension AppModel {
    func showTrailer(_ request: TrailerRequest) {
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { trailer = request }
    }

    func closeTrailer() {
        withAnimation(Motion.pick(Motion.close, reduce: reduceMotion)) { trailer = nil }
    }
}
