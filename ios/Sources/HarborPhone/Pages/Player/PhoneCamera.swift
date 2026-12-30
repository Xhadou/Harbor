import HarborKit
import HarborPlayer
import UIKit

/// The line's pictures with an eye on the phone: over the whole film only on Wi-Fi, else none but where the finger is.
final class PhoneCamera: FilmCamera {
    /// What the phone can spare for pictures nobody has asked for yet.
    enum Spare { case all, finger, none }

    /// Over a whole film on Wi-Fi: as many as this, no closer than this in seconds, and no more than fifty megabytes.
    static let limits = KeyCamera.Limits(most: 120, apart: 15, budget: 50 << 20, together: 4)

    private let pictures: any FilmCamera, local: Bool
    private let spare: @MainActor @Sendable (Bool) -> Spare
    var taken: AsyncStream<FilmPicture> { pictures.taken }

    init(_ pictures: any FilmCamera, local: Bool, spare: @escaping @MainActor @Sendable (Bool) -> Spare = PhoneCamera.now) {
        (self.pictures, self.local, self.spare) = (pictures, local, spare)
    }

    @MainActor static func now(local: Bool) -> Spare {
        if UIApplication.shared.applicationState != .active { return .none }
        if PhoneState.shared.saving { return .finger }
        return local || (Reach.shared.free && !Reach.shared.sparing) ? .all : .finger
    }

    func open() async -> Bool { await pictures.open() }

    /// Not opened a second time for nothing where that costs somebody.
    func prepare() async { if await spare(local) == .all { await pictures.prepare() } }
    func picture(at seconds: Double) async -> Data? { await pictures.picture(at: seconds) }

    func prefetch(_ places: [Double], pointed: Bool, duration: Double?, helpers: Int) async {
        switch await spare(local) {
        case .none: await pictures.prefetch([], pointed: pointed, duration: nil, helpers: 0)
        // The two nearest the finger, not a whole stretch of them.
        case .finger: await pictures.prefetch(pointed ? Array(places.prefix(2)) : [], pointed: pointed, duration: nil, helpers: 0)
        case .all: await pictures.prefetch(places, pointed: pointed, duration: duration, helpers: helpers)
        }
    }

    func place(for seconds: Double) -> Double { pictures.place(for: seconds) }
    func know(_ places: Set<Int>) { pictures.know(places) }
    func stop() { pictures.stop() }
}
