import HarborKit
import Network
import Observation

/// Whether there is a network at all: what a page that couldn't be had says of it, and when it is asked for again.
@MainActor
@Observable
final class Reach {
    static let shared = Reach()
    private(set) var on = true { didSet { if on, !oldValue { PicturesAgain.shared.ask() } } }
    /// Low Data Mode is on for this network.
    private(set) var sparing = false
    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        // For looking at the pages without internet, which the simulator can't be made to be.
        if HarborEnvironment.current["HARBOR_DEV_OFFLINE"] != nil { on = false; return }
        monitor.pathUpdateHandler = { [weak self] path in
            let on = path.status == .satisfied, sparing = path.isConstrained
            Task { @MainActor in if self?.on != on { self?.on = on }; if self?.sparing != sparing { self?.sparing = sparing } }
        }
        monitor.start(queue: .global(qos: .utility))
    }
}
