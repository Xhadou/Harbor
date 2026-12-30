import AVFoundation
import CallKit
import HarborKit
import Observation
import SwiftUI

/// How trailers play by themselves while looking around, on this phone: each profile's own. The account has a setting for
/// the Mac's, which is another thing: a phone is on mobile data, and in company.
enum TrailerMode: String, CaseIterable {
    case sound, muted, off
    @MainActor var words: String { switch self { case .sound: tr("With sound"); case .muted: tr("Muted"); case .off: tr("Off") } }
}

@MainActor @Observable
final class TrailerChoice {
    static let shared = TrailerChoice()
    private var changes = 0

    private static func key(_ what: String, _ app: AppModel) -> String? { app.active.map { "harbor.phone.trailers.\(what).\($0.syncId)" } }

    func mode(_ app: AppModel) -> TrailerMode {
        _ = changes
        return Self.key("mode", app).flatMap(app.store.string).flatMap(TrailerMode.init) ?? .muted
    }
    func set(_ mode: TrailerMode, _ app: AppModel) { keep(mode.rawValue, "mode", app); TrailerStage.shared.forget() }

    func mobile(_ app: AppModel) -> Bool {
        _ = changes
        return Self.key("mobile", app).flatMap(app.store.string) == "1"
    }
    func set(mobile: Bool, _ app: AppModel) { keep(mobile ? "1" : "0", "mobile", app) }

    private func keep(_ value: String, _ what: String, _ app: AppModel) {
        guard let k = Self.key(what, app) else { return }
        app.store.set(value, for: k)
        changes += 1
    }
}

/// Whether a trailer may play by itself behind a picture.
struct TrailerLeave: Equatable {
    var mode = TrailerMode.muted
    var net = DownloadNet.Way.wifi
    /// Mobile data may be used for it.
    var mobile = false
    /// The month's limit for it is reached.
    var spent = false
    /// Its picture is on screen, in front and left alone.
    var rests = true
    /// Reduce Motion.
    var still = false
    /// The page is read out.
    var spoken = false
    /// Low Power Mode.
    var saving = false
    /// On the phone with somebody.
    var calling = false
    /// A film is open, on its page or in the small window.
    var film = false

    var given: Bool { mode != .off && rests && !still && !spoken && !saving && !calling && !film && (net == .wifi || net == .mobile && mobile && !spent) }
}

/// What the phone itself is at that keeps trailers from starting.
@MainActor @Observable
final class PhoneState: NSObject, CXCallObserverDelegate {
    static let shared = PhoneState()
    private(set) var saving = ProcessInfo.processInfo.isLowPowerModeEnabled
    private(set) var calling = false
    @ObservationIgnored private let calls = CXCallObserver()

    private override init() {
        super.init()
        calling = calls.calls.contains { !$0.hasEnded }
        calls.setDelegate(self, queue: .main)
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saving = ProcessInfo.processInfo.isLowPowerModeEnabled }
        }
    }

    nonisolated func callObserver(_ observer: CXCallObserver, callChanged call: CXCall) {
        MainActor.assumeIsolated { calling = calls.calls.contains { !$0.hasEnded } }
    }
}

/// How much of a trailer's picture is a black bar. Most are 16:9 files with a wider film inside: covering a tall frame, the
/// bars would lie across its top and foot. Always cutting for the widest film would throw much of the others away.
enum BlackBars {
    /// The bar at the top and the one at the foot as a share of the height, from each line's brightest point (0–255); nil
    /// where the picture is too dark to tell.
    static func share(_ lines: [UInt8]) -> Double? {
        guard let most = lines.max(), most > 60 else { return nil }
        let dark = { (l: UInt8) in l < 24 }
        let bar = min(lines.prefix(while: dark).count, lines.reversed().prefix(while: dark).count)
        let share = Double(bar) / Double(lines.count)
        // Wider than any film: a night, with one light in the middle.
        return share > 0.2 ? nil : share
    }

    /// Enlarged by this, a picture that covers its place has none of them.
    static func zoom(_ share: Double?) -> CGFloat { share.map { $0 < 0.01 ? 1 : 1.02 / (1 - 2 * $0) } ?? 1.35 }

    /// Each line's brightest point, leaving out the sides, where a channel's sign may stand.
    static func lines(_ b: CVPixelBuffer) -> [UInt8] {
        CVPixelBufferLockBaseAddress(b, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(b) else { return [] }
        let w = CVPixelBufferGetWidth(b), row = CVPixelBufferGetBytesPerRow(b)
        return (0..<CVPixelBufferGetHeight(b)).map { y in
            let line = base.advanced(by: y * row).assumingMemoryBound(to: UInt8.self)
            var most: UInt8 = 0
            for x in stride(from: w / 5, to: w * 4 / 5, by: 2) { most = max(most, line[x * 4], line[x * 4 + 1], line[x * 4 + 2]) }
            return most
        }
    }
}
