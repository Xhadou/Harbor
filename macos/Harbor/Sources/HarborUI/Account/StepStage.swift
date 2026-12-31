import HarborKit
import SwiftUI

/// Shows one step at a time. The one that leaves slides away to the side it was read from while the next comes from
/// the other, and the other way round on the way back; a step called back while it still leaves turns round where it is.
struct StepStage<Page: Hashable, Step: View>: View {
    let page: Page
    /// How far in the page is: a smaller one than before is a way back.
    let depth: Int
    @ViewBuilder let step: (Page) -> Step
    @State private var up: [Up]

    private struct Up: Identifiable {
        let id: Page
        /// 0 is in place, 1 still to come, -1 passed.
        var at: Double
    }

    private struct Moment: Equatable { let page: Page, depth: Int }

    init(page: Page, depth: Int, @ViewBuilder step: @escaping (Page) -> Step) {
        self.page = page
        self.depth = depth
        self.step = step
        _up = State(initialValue: [Up(id: page, at: 0)])
    }

    var body: some View {
        ZStack {
            ForEach(up) { u in
                step(u.id)
                    .environment(\.stepAt, u.at)
                    .disabled(u.id != page).allowsHitTesting(u.id == page).accessibilityHidden(u.id != page)
                    .transition(.identity)
            }
        }
        .frame(maxWidth: .infinity)
        .onChange(of: Moment(page: page, depth: depth)) { old, new in
            guard old.page != new.page else { return }
            let side: Double = new.depth >= old.depth ? 1 : -1
            if !up.contains(where: { $0.id == new.page }) { up.append(Up(id: new.page, at: side)) }
            // Making a step and handing it the keyboard takes longer than a frame: they move once it stands there.
            Task {
                try? await Task.sleep(for: .milliseconds(30))
                place(old.page, -side)
                place(new.page, 0)
            }
        }
        .task(id: page) {
            guard up.count > 1, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            withAnimation(Motion.quick) { up.removeAll { $0.id != page } }
        }
    }

    private func place(_ p: Page, _ at: Double) {
        if let i = up.firstIndex(where: { $0.id == p }), up[i].at != at { up[i].at = at }
    }
}

extension EnvironmentValues {
    @Entry var stepAt: Double = 0
}

extension View {
    /// Moves with its step, a little after the part above it.
    func stepPart(_ order: Int) -> some View { modifier(StepPart(order: order)) }
}

private struct StepPart: ViewModifier {
    let order: Int
    @Environment(\.stepAt) private var at
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let here = at == 0, after = Double(order) * 0.045
        content
            // Moved in one piece: a colour that fades under the pointer meanwhile would else take the words' place along
            // in its own animation, and they shake.
            .geometryGroup()
            .offset(x: reduceMotion ? 0 : at * 150 * (direction == .rightToLeft ? -1 : 1))
            .animation(.spring(duration: 0.6, bounce: 0).delay(after), value: at)
            .opacity(here ? 1 : 0)
            // The one that leaves is gone before the next is read.
            .animation(here ? .easeOut(duration: 0.36).delay((reduceMotion ? 0.1 : 0.13) + after) : .easeOut(duration: 0.2).delay(after * 0.6), value: at)
    }
}
