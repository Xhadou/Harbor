import SwiftUI

/// The one lit row of a list, moved by the arrow keys and by the pointer alike.
struct ListLight {
    var at = 0
    /// Counts the keys' steps: they bring the row into view, the pointer doesn't.
    private(set) var steps = 0
    /// Where the pointer rested at the last step: until it moves, what slides under it isn't pointed at.
    private var rested = NSEvent.mouseLocation

    mutating func step(_ to: Int) {
        guard to != at else { return }
        (at, rested) = (to, NSEvent.mouseLocation)
        steps += 1
    }

    mutating func point(_ to: Int) {
        if to != at, rested != NSEvent.mouseLocation { at = to }
    }
}

extension View {
    func points(_ light: Binding<ListLight>, at row: Int) -> some View {
        onContinuousHover { if case .active = $0 { light.wrappedValue.point(row) } }
    }
}
