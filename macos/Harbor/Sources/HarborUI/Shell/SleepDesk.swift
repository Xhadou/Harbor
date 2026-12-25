import HarborKit
import SwiftUI

/// The timer that pauses what plays, for the whole app: the player's own panel and the moon beside Downloads set the same one.
@MainActor
@Observable
final class SleepDesk {
    var timer = SleepTimer.off { didSet { if timer != oldValue { runOut() } } }
    @ObservationIgnored private var ending: Task<Void, Never>?

    /// With nothing playing it just ends; a film looks at it itself, and takes it off first.
    private func runOut() {
        ending?.cancel()
        guard let left = timer.left(Date()) else { return }
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(left + 2))
            guard !Task.isCancelled, let self, self.timer.due(Date()) else { return }
            self.timer = .off
        }
    }
}
