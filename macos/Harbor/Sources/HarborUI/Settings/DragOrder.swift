import HarborKit
import SwiftUI

/// The line of a list that is held, and how far the pointer is past the place it has reached.
struct CarriedLine: Equatable {
    var id: String
    var from: Int
    var offset: CGFloat
}

/// What a line of an ordered list is taken by. The line follows the pointer; the others make way as it passes them.
struct DragGrip: View {
    let id: String
    /// Every line's id, as they stand now.
    let order: [String]
    @Binding var held: CarriedLine?
    let reduce: Bool
    let move: (Int, Int) -> Void
    /// A line of one row of words, with the hairline over it.
    private static let height: CGFloat = 61

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "line.3.horizontal").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkSubtle).frame(width: 26, height: 40).contentShape(Rectangle())
                .help(tr("Drag to reorder")).pointerStyle(held?.id == id ? .grabActive : .grabIdle)
                .gesture(drag)
            Text(verbatim: "\((order.firstIndex(of: id) ?? 0) + 1)").font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                .frame(width: 18, alignment: .leading).contentTransition(.numericText())
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .pages)
            .onChanged { g in
                guard let now = order.firstIndex(of: id) else { return }
                let from = held?.id == id ? held!.from : now
                let to = max(0, min(order.count - 1, from + Int((g.translation.height / Self.height).rounded())))
                if to != now { withAnimation(Motion.pick(Motion.quick, reduce: reduce)) { move(now, to) } }
                held = CarriedLine(id: id, from: from, offset: g.translation.height - CGFloat(to - from) * Self.height)
            }
            .onEnded { _ in withAnimation(Motion.pick(Motion.quick, reduce: reduce)) { held = nil } }
    }
}

extension View {
    /// Where a held line stands; the others are left where they are.
    func carried(_ id: String, _ held: CarriedLine?) -> some View {
        let on = held?.id == id
        return offset(y: on ? held?.offset ?? 0 : 0).zIndex(on ? 1 : 0)
    }
}

extension Array {
    /// The same with one of them taken out and put back at another place.
    func moving(_ from: Int, to: Int) -> [Element] {
        guard indices.contains(from), indices.contains(to), from != to else { return self }
        var out = self
        out.insert(out.remove(at: from), at: to)
        return out
    }
}
