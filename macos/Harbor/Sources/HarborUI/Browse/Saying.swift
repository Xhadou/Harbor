import HarborKit
import SwiftUI

/// A short word on what just happened, at the bottom of the window for a moment.
public struct Saying: Hashable, Sendable {
    var id = UUID()
    var text: String
    var symbol: String
}
