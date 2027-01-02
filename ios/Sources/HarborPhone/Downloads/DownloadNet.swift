import Foundation
import HarborKit
import Network
import Observation

/// What the phone is connected by, as far as the downloads ask.
@MainActor @Observable
final class DownloadNet {
    static let shared = DownloadNet()
    enum Way: String { case none, mobile, wifi }
    /// Why nothing comes for now.
    enum Wait: Equatable { case offline, wifi }

    private(set) var way: Way
    @ObservationIgnored private let monitor = NWPathMonitor()

    /// One that stays as it is.
    init(_ way: Way) { self.way = way }

    private init() {
        way = .wifi
        // For test runs: "none", "mobile" or "wifi", whatever the simulator has.
        if let said = Self.said(HarborEnvironment.current) { way = said; return }
        monitor.pathUpdateHandler = { path in
            let way = Self.way(satisfied: path.status == .satisfied, wifi: path.usesInterfaceType(.wifi), cellular: path.usesInterfaceType(.cellular))
            Task { @MainActor in if DownloadNet.shared.way != way { DownloadNet.shared.way = way } }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    nonisolated static func said(_ environment: [String: String]) -> Way? { environment["HARBOR_DEV_NET"].flatMap(Way.init) }

    /// iOS brings mobile data in beside a weak Wi-Fi, so that a connection uses both: it is on Wi-Fi while that is used too.
    /// Whatever must not cost mobile data says so on its own request.
    nonisolated static func way(satisfied: Bool, wifi: Bool, cellular: Bool) -> Way {
        !satisfied ? .none : cellular && !wifi ? .mobile : .wifi
    }

    nonisolated static func wait(_ way: Way, mobile allowed: Bool) -> Wait? {
        switch way {
        case .none: .offline
        case .mobile: allowed ? nil : .wifi
        case .wifi: nil
        }
    }
}
