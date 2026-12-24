import Network
import Observation

/// Whether there is a network at all: what a page that couldn't be had says of it, and when it is asked for again.
@MainActor
@Observable
final class Reach {
    static let shared = Reach()
    private(set) var on = true
    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let on = path.status == .satisfied
            Task { @MainActor in if self?.on != on { self?.on = on } }
        }
        monitor.start(queue: .global(qos: .utility))
    }
}
