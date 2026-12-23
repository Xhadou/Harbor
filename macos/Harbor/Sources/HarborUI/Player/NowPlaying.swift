import AppKit
import HarborKit
import MediaPlayer

/// The film in the system's Now Playing, the media keys, and a Mac that stays awake while it runs.
@MainActor
final class NowPlaying {
    private weak var model: PlayerModel?
    private var awake: NSObjectProtocol?
    private var said = ""
    private var saidAt = -100.0
    private var artwork: (url: String, image: MPMediaItemArtwork)?
    private var targets: [(MPRemoteCommand, Any)] = []

    init(model: PlayerModel) { self.model = model }

    func start() {
        let c = MPRemoteCommandCenter.shared()
        on(c.playCommand) { $0.run() }
        on(c.pauseCommand) { $0.rest() }
        on(c.togglePlayPauseCommand) { $0.togglePause() }
        on(c.nextTrackCommand) { $0.step(1) }
        on(c.previousTrackCommand) { $0.step(-1) }
        c.skipForwardCommand.preferredIntervals = [NSNumber(value: model?.seekForward ?? 10)]
        c.skipBackwardCommand.preferredIntervals = [NSNumber(value: model?.seekBack ?? 10)]
        on(c.skipForwardCommand) { $0.seek(by: $0.seekForward) }
        on(c.skipBackwardCommand) { $0.seek(by: -$0.seekBack) }
        let seek = c.changePlaybackPositionCommand
        targets.append((seek, seek.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let to = e.positionTime
            Task { @MainActor in self?.model?.go(to: to) }
            return .success
        }))
    }

    private func on(_ command: MPRemoteCommand, _ act: @escaping @MainActor (PlayerModel) -> Void) {
        command.isEnabled = true
        targets.append((command, command.addTarget { [weak self] _ in
            Task { @MainActor in if let m = self?.model { act(m) } }
            return .success
        }))
    }

    /// From the player's tick; the system is told only when something it can't work out has changed.
    func tick() {
        guard let model else { return }
        model.app?.extras.discord.follow(model)
        model.app?.extras.social.follow(model)
        let s = model.state
        // A television takes the film from this Mac, so the Mac stays up, though its display need not.
        let paused = model.resting, position = model.at
        keepAwake(!paused && !(s.ended && !model.cast.active) && model.current, display: !model.cast.onScreen)
        let r = model.request
        let center = MPNowPlayingInfoCenter.default()
        MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled = model.canStep(1)
        MPRemoteCommandCenter.shared().previousTrackCommand.isEnabled = model.canStep(-1)
        let key = "\(r.id)|\(paused)|\(s.speed)|\(s.duration ?? 0)|\(artwork?.url ?? "")"
        let expected = saidAt
        if key == said, abs(position - expected) < 2 { if !paused { saidAt += 0.25 * s.speed }; return }
        said = key
        saidAt = position
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: r.episode.map { "\(tr("S{s} E{e}", ["s": $0.season, "e": $0.episode])) · \($0.label)" } ?? r.title.name,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: paused ? 0 : s.speed,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: r.isLive,
        ]
        if r.episode != nil { info[MPMediaItemPropertyArtist] = r.title.name }
        if let d = s.duration { info[MPMediaItemPropertyPlaybackDuration] = d }
        if let artwork, artwork.url == r.title.poster ?? r.title.backdrop { info[MPMediaItemPropertyArtwork] = artwork.image } else { fetchArtwork(r.title.poster ?? r.title.backdrop) }
        center.nowPlayingInfo = info
        center.playbackState = paused ? .paused : .playing
    }

    private var fetching: String?
    private func fetchArtwork(_ url: String?) {
        guard let url, fetching != url else { return }
        fetching = url
        Task {
            guard let image = await ImageCache.shared.image(url, pixels: 512) else { return }
            let size = CGSize(width: image.width, height: image.height)
            // Asked for on a thread of the system's own.
            artwork = (url, MPMediaItemArtwork(boundsSize: size) { @Sendable _ in NSImage(cgImage: image, size: size) })
        }
    }

    private var lit = true
    private func keepAwake(_ on: Bool, display: Bool = true) {
        if on, awake != nil, display != lit { keepAwake(false) }
        if on, awake == nil {
            lit = display
            awake = ProcessInfo.processInfo.beginActivity(options: display ? [.idleDisplaySleepDisabled, .idleSystemSleepDisabled, .userInitiated] : [.idleSystemSleepDisabled, .userInitiated],
                                                          reason: "Harbor playback")
        } else if !on, let held = awake {
            ProcessInfo.processInfo.endActivity(held)
            awake = nil
        }
    }

    func stop() {
        model?.app?.extras.discord.stopped()
        model?.app?.extras.social.stopped()
        keepAwake(false)
        for (command, target) in targets { command.removeTarget(target) }
        targets = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }
}
