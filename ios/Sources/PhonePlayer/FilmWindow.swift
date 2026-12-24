import AVFoundation
import AVKit
import UIKit

/// iOS's picture-in-picture window over a player that isn't AVPlayer.
@MainActor
final class FilmWindow: NSObject {
    enum Change { case willStart, started, failed(String), willStop, restore((Bool) -> Void), stopped }
    private var controller: AVPictureInPictureController?
    private var watch: NSKeyValueObservation?
    private let place: () -> (at: Double, of: Double?, paused: Bool)
    private let play: (Bool) -> Void
    private let skip: (Double) async -> Void
    private let changed: (Change) -> Void
    private(set) var on = false
    private(set) var possible = false

    init(_ layer: AVSampleBufferDisplayLayer, place: @escaping () -> (at: Double, of: Double?, paused: Bool), play: @escaping (Bool) -> Void,
         skip: @escaping (Double) async -> Void, changed: @escaping (Change) -> Void) {
        self.place = place; self.play = play; self.skip = skip; self.changed = changed
        super.init()
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let c = AVPictureInPictureController(contentSource: .init(sampleBufferDisplayLayer: layer, playbackDelegate: self))
        c.canStartPictureInPictureAutomaticallyFromInline = true
        c.delegate = self
        controller = c
        watch = c.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] c, _ in
            let now = c.isPictureInPicturePossible
            DispatchQueue.main.async { self?.possible = now }
        }
    }

    func start() { controller?.startPictureInPicture() }
    func stop() { controller?.stopPictureInPicture() }
    /// Told whenever the film pauses, goes on, jumps or changes its length.
    func refresh() { controller?.invalidatePlaybackState() }
    /// Lets go for good; without this a window could open over a film that is over.
    func end() { controller?.contentSource = nil; controller = nil }
}

extension FilmWindow: @preconcurrency AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerWillStartPictureInPicture(_ c: AVPictureInPictureController) { on = true; refresh(); changed(.willStart) }
    func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) { refresh(); changed(.started) }
    func pictureInPictureController(_ c: AVPictureInPictureController, failedToStartPictureInPictureWithError error: any Error) { on = false; changed(.failed(error.localizedDescription)) }
    func pictureInPictureControllerWillStopPictureInPicture(_ c: AVPictureInPictureController) { changed(.willStop) }
    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) { on = false; changed(.stopped) }
    func pictureInPictureController(_ c: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) { changed(.restore(done)) }
}

extension FilmWindow: @preconcurrency AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) { play(playing) }
    func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool { place().paused }
    /// The layer runs on the host's clock, so the film began as long ago as it has played.
    func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
        let p = place()
        guard let of = p.of, of > 0 else { return CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity) }
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        return CMTimeRange(start: now - CMTime(seconds: p.at, preferredTimescale: 90000), duration: CMTime(seconds: of, preferredTimescale: 90000))
    }
    func pictureInPictureController(_ c: AVPictureInPictureController, didTransitionToRenderSize size: CMVideoDimensions) {}
    func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval by: CMTime, completion done: @escaping () -> Void) {
        nonisolated(unsafe) let done = done
        Task { await skip(by.seconds); refresh(); done() }
    }
}
