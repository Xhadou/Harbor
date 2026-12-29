import AVFAudio

/// The phone has one sound session, and a film switches it off as it goes: mpv when it lets go of its output, the
/// player after it. The next film waits till that is over, and nobody does it while another film is there.
@MainActor
final class FilmSound {
    static let shared = FilmSound {
        await Task.detached { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }.value
    }
    private let off: () async -> Void
    private var here: Set<ObjectIdentifier> = [], going: Set<ObjectIdentifier> = []

    init(off: @escaping () async -> Void) { self.off = off }

    func comes(_ film: ObjectIdentifier) { here.insert(film) }
    /// It is being closed, and `gone` follows.
    func goes(_ film: ObjectIdentifier) { if here.contains(film) { going.insert(film) } }
    func isFree(for film: ObjectIdentifier) -> Bool { going.subtracting([film]).isEmpty }
    func gone(_ film: ObjectIdentifier) async {
        goes(film)
        here.remove(film)
        if here.isEmpty { await off() }
        going.remove(film)
    }
    func forget(_ film: ObjectIdentifier) { here.remove(film); going.remove(film) }
}
