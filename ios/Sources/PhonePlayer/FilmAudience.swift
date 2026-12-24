/// Who sees the film: the screen, iOS's small window, or nobody. What happens to the app, the window, the lock
/// and the sound comes in as events; what the player has to do about it goes out as orders, in their order.
public struct FilmAudience: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        /// The app: about to lose the screen, gone from it, on its way back, in front again.
        case leaves, gone, returns, front
        case locked, unlocked
        /// Its button in the app, and what iOS says of it.
        case windowAsked, windowOpens, windowFailed, windowClosing, windowRestores, windowClosed
        /// The film's page couldn't be brought back for it.
        case pageMissing
        /// The window is a scene of its own: a locked phone puts it out of sight.
        case windowHidden, windowSeen
        /// iOS no longer lets the app draw with the GPU.
        case drawingRefused
        /// Somebody asked: a finger, the lock screen, headphones.
        case play, pause
        case callBegan, callEnded(goOn: Bool)
        case headphonesOut
    }

    public enum Order: Equatable, Sendable {
        case showInWindow, showOnScreen, closeWindow
        /// Once it has its picture.
        case openWindow
        case play, pause, save
        /// The picture is let go of while only the sound is wanted, and asked back.
        case soundOnly, pictureBack
        case drawInSoftware, drawOnGPU
        /// A new decoder, before a frame is wanted from the one iOS took.
        case renewDecoder
        /// The window was closed with no page behind it.
        case end
    }

    /// The page was put away on purpose, and the film goes on over the rest of the app.
    public var aside = false
    public private(set) var windowOn = false
    /// Nothing shows the film.
    public private(set) var unseen = false
    private var away = false, wasAway = false, restoring = false, closing = false, isLocked = false
    private var inWindow = false, software = false
    /// Asked for from the lock screen or a headset while nothing shows the film.
    public private(set) var soundAlone = false
    /// It ran when it went out of sight, or was asked to since: it goes on when somebody sees it again.
    private var goesOn = false
    private var inCall = false, heldByCall = false
    /// iOS may have taken the decoder. mpv would only notice at the next frame, and draw that one late.
    private var decoderLost = false

    public init() {}

    public mutating func hear(_ e: Event, playing: Bool) -> [Order] {
        switch e {
        case .leaves:
            // Before iOS opens the window by itself: its picture has to be the one on screen now.
            guard playing, !windowOn, !inWindow else { return [] }
            inWindow = true
            return [.showInWindow]
        case .gone:
            away = true; wasAway = true
            return windowOn ? [.save] : rest(playing)
        case .returns:
            away = false
            var out: [Order] = []
            if software { software = false; decoderLost = false; out.append(.drawOnGPU) }
            out += renew()
            return windowOn ? out : out + seen(playing: true)
        case .front:
            defer { wasAway = false }
            away = false
            if windowOn {
                // Opened by its icon while the window is up: the film belongs back in the app.
                guard wasAway, !aside, !restoring else { return [] }
                restoring = true
                return renew() + seen(playing: true) + [.closeWindow]
            }
            return inWindow ? seen(playing: true) + screen() : []

        case .locked: isLocked = true; decoderLost = true; return []
        case .unlocked: isLocked = false; return windowOn || !unseen ? renew() : []

        case .windowAsked:
            guard !windowOn else { return [] }
            inWindow = true
            return [.openWindow]
        case .windowOpens:
            windowOn = true; restoring = false; closing = false
            defer { inWindow = true }
            // It may come when the app is gone already.
            return (inWindow ? [] : [.showInWindow]) + seen(playing: true)
        case .windowFailed:
            windowOn = false
            return away ? rest(playing) : screen()
        case .windowClosing: closing = true; return []
        case .windowRestores: restoring = true; return []
        case .pageMissing: restoring = false; return []
        case .windowClosed:
            let back = restoring
            windowOn = false; restoring = false; closing = false
            if back { return away ? rest(playing) : screen() }
            goesOn = false
            if aside { return [.pause, .save, .end] }
            if away { return rest(playing, goesOn: false) }
            return [.pause, .save] + screen()
        case .windowHidden: return windowOn && !closing ? rest(playing) : []
        case .windowSeen: return windowOn && !closing ? renew() + seen(playing: false) : []

        case .drawingRefused:
            decoderLost = true
            guard windowOn, away, !unseen, !isLocked, !software else { return [] }
            software = true
            return [.drawInSoftware]

        case .play:
            // Whoever plays has done with the call, which iOS doesn't always say is over.
            inCall = false; heldByCall = false
            goesOn = unseen
            guard unseen, !soundAlone else { return [.play] }
            soundAlone = true
            return [.soundOnly, .play]
        case .pause: heldByCall = false; goesOn = false; return [.pause]

        case .callBegan:
            inCall = true
            heldByCall = playing || goesOn
            goesOn = false
            return playing ? [.pause, .save] : []
        case .callEnded(let on):
            inCall = false
            guard heldByCall else { return [] }
            heldByCall = false
            guard on else { return [] }
            if unseen, !soundAlone { goesOn = true; return [] }
            return [.play]
        case .headphonesOut:
            goesOn = false; heldByCall = false
            return playing ? [.pause, .save] : []
        }
    }

    /// A file is loaded: whether it has to wait on its first picture. It runs once somebody sees it, or the call is over.
    public mutating func loads(paused: Bool) -> Bool {
        if inCall, !paused { heldByCall = true; return true }
        guard unseen, !soundAlone else { return paused }
        goesOn = !paused
        return true
    }

    /// Nobody sees it: it rests where it is, its picture track kept, so that nothing has to be fetched again.
    private mutating func rest(_ playing: Bool, goesOn on: Bool = true) -> [Order] {
        decoderLost = true
        guard !unseen else { return playing && !soundAlone ? [.pause, .save] : [.save] }
        unseen = true
        goesOn = on && playing
        return playing ? [.pause, .save] : [.save]
    }

    private mutating func seen(playing: Bool) -> [Order] {
        var out: [Order] = []
        if soundAlone { soundAlone = false; out.append(.pictureBack) }
        if unseen { unseen = false; if !windowOn { inWindow = false; out.append(.showOnScreen) } }
        if playing, goesOn, !inCall { goesOn = false; out.append(.play) }
        return out
    }

    private mutating func screen() -> [Order] {
        guard inWindow else { return [] }
        inWindow = false
        return [.showOnScreen]
    }

    private mutating func renew() -> [Order] {
        guard decoderLost, !isLocked else { return [] }
        decoderLost = false
        // Without a picture there is none; it gets a new one with the picture.
        return soundAlone ? [] : [.renewDecoder]
    }
}
