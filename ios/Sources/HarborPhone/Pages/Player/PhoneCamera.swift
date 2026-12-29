import HarborKit
import HarborPlayer
import UIKit

/// The line's pictures with an eye on the phone: over the whole film only on Wi-Fi, else none but where the finger is.
final class PhoneCamera: FilmCamera {
    /// What the phone can spare for pictures nobody has asked for yet.
    enum Spare { case all, finger, none }

    /// As many as this over a film, and no closer than this, in seconds.
    static let most = 63, apart = 30.0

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
        let wanted: [Double] = switch await spare(local) {
        case .none: []
        // The two nearest the finger, not a whole stretch of them.
        case .finger: pointed ? Array(places.prefix(2)) : []
        case .all: places + (duration.map { PicturePlaces.spread(over: $0, most: Self.most, apart: Self.apart) } ?? [])
        }
        await pictures.prefetch(wanted, pointed: pointed, duration: nil, helpers: 0)
    }

    func know(_ places: Set<Int>) { pictures.know(places) }
    func stop() { pictures.stop() }
}
