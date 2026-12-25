import HarborKit
import SwiftUI

/// When pictures that failed are asked for once more: the connection is back, a page is pulled down, or, on a line that
/// is there and gives nothing, a few times by itself. Only those in sight ask, and none that its host doesn't have.
@MainActor
@Observable
final class PicturesAgain {
    static let shared = PicturesAgain()
    private(set) var turn = 0
    @ObservationIgnored private let waits: [Duration]
    @ObservationIgnored private let online: () -> Bool
    @ObservationIgnored private var tried = 0
    @ObservationIgnored private var waiting: Task<Void, Never>?

    init(waits: [Duration] = [.seconds(8), .seconds(25), .seconds(60)], online: @escaping () -> Bool = { Reach.shared.on }) { self.waits = waits; self.online = online }

    /// The connection is back, or somebody asked for the page anew.
    func ask() {
        waiting?.cancel(); waiting = nil
        tried = 0
        turn += 1
    }

    func failed() {
        // Without a connection its return is waited for.
        guard waiting == nil, tried < waits.count, online() else { return }
        let wait = waits[tried]
        tried += 1
        waiting = Task { [weak self] in
            guard (try? await Task.sleep(for: wait)) != nil else { return }
            self?.waiting = nil
            self?.turn += 1
        }
    }
}

extension View {
    /// `missing`: what this shows couldn't be had. `again` is then called whenever it is worth another try.
    func asksAgain(_ missing: Bool, _ again: @escaping () -> Void) -> some View {
        onChange(of: missing ? PicturesAgain.shared.turn : -1) { was, now in if was >= 0, now > was { again() } }
    }

    /// Pulled down, the page's pictures are asked for again too.
    func refreshes(_ work: @escaping () async -> Void) -> some View { refreshable { PicturesAgain.shared.ask(); await work() } }
}
