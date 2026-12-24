import HarborKit
import SwiftUI

/// Where each card sits in the window, so a title can grow out of the one pressed. Written as the
/// cards move and read only on a press, so keeping it up to date redraws nothing.
@MainActor
final class FrameBook {
    private var frames: [String: CGRect] = [:]
    func set(_ key: String, _ rect: CGRect) { frames[key] = rect }
    subscript(_ key: String) -> CGRect? { frames[key] }
}

/// A card's identity on a page: which row and which title, for focus and for where a title grows from.
struct CardID: Hashable {
    var row: String
    var item: String
    var key: String { "\(row)#\(item)" }
}
