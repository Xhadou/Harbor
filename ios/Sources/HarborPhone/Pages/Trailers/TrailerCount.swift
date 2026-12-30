import AVFoundation
import HarborKit

/// Counts what a trailer fetches. The system's player does that itself, and only says afterwards how much it was.
@MainActor
enum TrailerCount {
    /// For as long as there is this player, whichever film is in it, and a last time once it is gone.
    @discardableResult
    static func follow(_ player: AVPlayer, meter: Meter = .shared, every: Duration = .seconds(1)) -> Task<Void, Never> {
        Task { [weak player] in
            var count = Count(meter: meter)
            repeat { count.look(at: player?.currentItem); try? await Task.sleep(for: every) } while player != nil
            count.look(at: nil)
        }
    }

    /// One film after the other: of each only what is new since the last look.
    @MainActor struct Count {
        let meter: Meter
        private var item: AVPlayerItem?
        private var had: Int64 = 0

        init(meter: Meter) { self.meter = meter }

        mutating func look(at now: AVPlayerItem?) {
            // What came for the last one since, before it is let go of.
            add()
            if now !== item { item = now; had = 0; add() }
        }

        private mutating func add() {
            guard let item, meter.takes((item.asset as? AVURLAsset)?.url) else { return }
            let all = (item.accessLog()?.events ?? []).reduce(Int64(0)) { $0 + max(0, $1.numberOfBytesTransferred) }
            guard all > had else { return }
            meter.add(.trailer, received: all - had)
            had = all
        }
    }
}
