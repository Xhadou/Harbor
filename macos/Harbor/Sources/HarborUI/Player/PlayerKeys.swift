import AppKit
import HarborKit
import HarborPlayer

/// Reads the keyboard for the player. A monitor and not the focus system: a click into a panel must
/// not cost the player its keys, and bindings can be any key with any modifier.
@MainActor
final class KeyWatch {
    private var monitor: Any?

    func start(_ handle: @escaping @MainActor (NSEvent) -> Bool) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
            let taken = MainActor.assumeIsolated { !PanelDesk.hasKeys && handle(event) }
            return taken ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    static var typing: Bool { NSApp.keyWindow?.firstResponder is NSTextView }
}

/// The wheel and two fingers on a trackpad, over the film: its volume. What scrolls by itself, a
/// panel or a list, keeps them.
@MainActor
final class WheelWatch {
    private var monitor: Any?
    private var wheel = WheelVolume()

    func start(_ model: PlayerModel) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self, weak model] e in
            nonisolated(unsafe) let e = e
            return MainActor.assumeIsolated { if let self, let model { self.take(e, model) } else { false } } ? nil : e
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func take(_ e: NSEvent, _ model: PlayerModel) -> Bool {
        if let app = model.appModel, app.docked {
            guard app.sideDock.overSound, e.window === PlayerModel.window else { return false }
            if let next = wheel.next(e, model) { model.setVolume(next * 100) }
            return true
        }
        guard e.window != nil, e.window === PlayerModel.window, e.window?.attachedSheet == nil, model.takesWheel, !PanelDesk.hasKeys,
              e.modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
        var under = e.window?.contentView?.superview?.hitTest(e.locationInWindow)
        while let v = under { if v is NSScrollView { return false }; under = v.superview }
        if let next = wheel.next(e, model) { model.setVolume(next * 100); model.sayVolume() }
        return true
    }
}

extension WheelVolume {
    /// The volume after a turn of the wheel, 1 being 100 %; nil where it didn't turn far enough.
    @MainActor mutating func next(_ e: NSEvent, _ model: PlayerModel) -> Double? {
        // A wheel counts lines; a line is 40 points, as in a web page.
        let line = e.hasPreciseScrollingDeltas ? 1.0 : 40
        let next = feed(dx: -e.scrollingDeltaX * line, dy: -e.scrollingDeltaY * line, inverted: e.isDirectionInvertedFromDevice, fine: e.modifierFlags.contains(.shift),
                        at: e.timestamp, current: model.state.volume / 100, max: model.kid ? 1 : model.extras.volumeMax / 100)
        if let next { SoundDesk.shared.volume(up: next * 100 > model.state.volume, model.appModel?.settings) }
        return next
    }
}

extension KeyStroke {
    init(_ e: NSEvent) {
        let named: [UInt16: String] = [
            53: "Escape", 49: "Space", 123: "ArrowLeft", 124: "ArrowRight", 125: "ArrowDown", 126: "ArrowUp", 115: "Home", 119: "End",
            36: "Enter", 76: "Enter", 48: "Tab", 51: "Backspace", 117: "Delete", 116: "PageUp", 121: "PageDown",
        ]
        let f = e.modifierFlags
        self.init(key: named[e.keyCode] ?? e.charactersIgnoringModifiers ?? "", us: Self.us[e.keyCode],
                  ctrl: f.contains(.control), shift: f.contains(.shift), alt: f.contains(.option), meta: f.contains(.command))
    }

    /// What each key gives on a US keyboard, for layouts whose letters are not Latin.
    private static let us: [UInt16: (String, String)] = {
        let keys: [(UInt16, String)] = [
            (0, "aA"), (1, "sS"), (2, "dD"), (3, "fF"), (4, "hH"), (5, "gG"), (6, "zZ"), (7, "xX"), (8, "cC"), (9, "vV"), (11, "bB"),
            (12, "qQ"), (13, "wW"), (14, "eE"), (15, "rR"), (16, "yY"), (17, "tT"), (31, "oO"), (32, "uU"), (34, "iI"), (35, "pP"),
            (37, "lL"), (38, "jJ"), (40, "kK"), (45, "nN"), (46, "mM"), (33, "[{"), (30, "]}"), (43, ",<"), (47, ".>"), (44, "/?"),
            (50, "`~"), (27, "-_"), (24, "=+"), (41, ";:"), (39, "'\""),
        ]
        return Dictionary(uniqueKeysWithValues: keys.map { ($0.0, (String($0.1.first!), String($0.1.last!))) })
    }()
}

extension PlayerModel {
    /// The small window answers to what makes sense in it; Escape leaves the whole screen, then puts the film back.
    private func inPicture(_ e: NSEvent, _ stroke: KeyStroke) -> Bool {
        if e.modifierFlags.contains(.command) { return false }
        guard let a = hotkeys.action(for: stroke) else { return false }
        guard e.type == .keyDown else { return true }
        switch a {
        case .close: pip.escape()
        case .pictureInPicture: pip.leave()
        case .fullScreen: if !e.isARepeat { pip.toggleFull() }
        case .playPause: if !e.isARepeat { togglePause() }
        case .seekBack, .seekForward, .seekBackShort, .seekForwardShort, .seekBack30, .seekForward30, .toStart, .toEnd,
             .volumeUp, .volumeDown, .mute, .subtitles, .subtitlesAlt, .subtitlesBack, .audio, .nextEpisode, .previousEpisode, .skip: perform(a)
        default: return true
        }
        pip.activity()
        return true
    }

    /// True when the key was the player's.
    func key(_ e: NSEvent) -> Bool {
        // The page behind the small player has the keys.
        if app?.docked == true { return false }
        let stroke = KeyStroke(e)
        if pip.on { return pip.hasKeys && !PanelDesk.hasKeys && inPicture(e, stroke) }
        guard let window = NSApp.keyWindow, window === Self.window else { return false }
        // A question's own view reads its keys.
        if !kid, sync.wants(e) { return false }
        if prompt != nil || app?.peerQuestion != nil || party?.leaving != nil { return false }
        if end.on { return end.key(e, stroke, self) }
        if tools.askLeave {
            guard e.type == .keyDown else { return true }
            if stroke.key == "Escape" { _ = tools.closeTop() } else if stroke.key == "Enter" { leave() }
            return true
        }
        if !tools.about.isEmpty { return aboutKey(e, stroke) }
        if cast.help != nil {
            if e.type == .keyDown, ["Escape", "Enter"].contains(stroke.key) { closeCastHelp() }
            return true
        }
        if KeyWatch.typing {
            // A field has the keys; Escape still puts away what it is in.
            guard e.type == .keyDown, stroke.key == "Escape" else { return false }
            window.makeFirstResponder(nil)
            _ = tools.closeTop()
            return true
        }
        if e.modifierFlags.contains(.command) { return false }
        if let live, live.recording {
            // Its fields and buttons read the rest.
            guard e.type == .keyDown, stroke.key == "Escape" || hotkeys.action(for: stroke) == .record else { return false }
            live.recording = false
            return true
        }
        if tools.editing, e.type == .keyDown, editKey(stroke) { return true }
        if let live, live.open { return live.key(e, hotkeys.action(for: stroke)) }
        if roomKey(e, stroke) { return true }
        if e.type == .keyDown ? steer(stroke) : steering, !tools.locked { return true }
        let action = hotkeys.action(for: stroke)
        if action == .playPause {
            if tools.locked { return true }
            if e.type == .keyUp { spaceUp() } else if !e.isARepeat { spaceDown() }
            return true
        }
        guard e.type == .keyDown else { return false }
        if tools.locked {
            if action == .lock { setLocked(false) }
            return true
        }
        if let action {
            if e.isARepeat, !Self.repeats.contains(action) { return true }
            perform(action, shift: stroke.shift)
            return true
        }
        if tools.panel != nil || tools.episodes { return false }
        if stroke.key.count == 1, let n = stroke.key.first?.wholeNumberValue, !stroke.ctrl, !stroke.alt, let d = state.duration {
            goTo(d * Double(n) / 10)
            return true
        }
        return false
    }

    static let repeats: Set<PlayerAction> = [
        .seekBack, .seekForward, .seekBackShort, .seekForwardShort, .seekBack30, .seekForward30, .frameBack, .frameForward,
        .volumeUp, .volumeDown, .zoomIn, .zoomOut, .subtitlesEarlier, .subtitlesLater, .subtitlesSmaller, .subtitlesLarger,
    ]

    /// The app's own window; the player is only ever in that one.
    static var window: NSWindow? { NSApp.windows.first { $0.title == "Harbor" } }
    static var isFullScreen: Bool { FullScreen.shared.isOn }

    /// What only the host of a watch party does.
    static let hostOnly: Set<PlayerAction> = [
        .slower, .faster, .frameBack, .frameForward, .loopStart, .loopEnd, .loopClear, .nextEpisode, .previousEpisode, .episodes, .skip, .undoSkip,
        .gif, .clip,
    ]

    /// T writes to the room, and Return in the lobby starts it.
    private func roomKey(_ e: NSEvent, _ stroke: KeyStroke) -> Bool {
        guard let room, room.inRoom, e.type == .keyDown, !e.isARepeat, !tools.locked else { return false }
        if stroke.key == "Enter", room.inLobby, room.isHost, tools.clear { room.start(); return true }
        guard stroke.key.lowercased() == "t" || stroke.us?.0 == "t", !stroke.ctrl, !stroke.alt, tools.panel == nil else { return false }
        guard !layout[.chat].hidden else { return false }
        tools.set { tools.writing = true }
        return true
    }

    func perform(_ a: PlayerAction, shift: Bool = false) {
        if follows, Self.hostOnly.contains(a) { room?.refuse(); return }
        switch a {
        case .close: escape()
        case .playPause: togglePause()
        case .fullScreen: FullScreen.shared.toggle()
        case .pictureInPicture: togglePictureInPicture()
        case .lock: if extras.lockButton { setLocked(true) }
        case .stats: tools.set { tools.stats.toggle() }
        case .console: tools.set { tools.console.toggle() }
        case .shortcuts: tools.set { tools.shortcuts.toggle() }
        case .editLayout: if !kid { editLayout() }
        case .skip: skipNow()
        case .undoSkip: undoSkip()
        case .crop:
            picture.cycleFill()
            tools.say("crop", tr("Aspect ratio"), tr(picture.fill.mode.label))
        case .zoomIn, .zoomOut:
            picture.zoom(a == .zoomIn ? 1 : -1)
            tools.say("plus.magnifyingglass", tr("Zoom"), "\(picture.fill.percent)%")
        case .screenshot: screenshot()
        case .gif: capture.toggleGif()
        case .clip: capture.choose()
        case .anime4kToggle, .anime4kOn, .anime4kOff: anime4K(a)
        case .seekBack: seekSaid(-seekBack)
        case .seekForward: seekSaid(seekForward)
        case .seekBackShort: seekSaid(-seekShort)
        case .seekForwardShort: seekSaid(seekShortForward)
        case .seekBack30: seekSaid(-30)
        case .seekForward30: seekSaid(30)
        case .frameBack:
            player.command(["frame-back-step"])
            tools.say("backward.frame.fill", tr("Frames"), tr("Previous frame"))
        case .frameForward:
            player.command(["frame-step"])
            tools.say("forward.frame.fill", tr("Frames"), tr("Next frame"))
        case .toStart: goTo(0)
        case .toEnd: if let d = state.duration { goTo(max(d - 0.5, 0)) }
        case .loopStart:
            player.set("ab-loop-a", String(format: "%.3f", state.position))
            tools.say("repeat", tr("A-B loop"), tr("Start set"))
        case .loopEnd:
            guard let a = state.loopStart, state.position > a + 0.1 else { return }
            player.set("ab-loop-b", String(format: "%.3f", state.position))
            tools.say("repeat", tr("A-B loop"), tr("End set"))
        case .loopClear:
            player.set("ab-loop-a", "no")
            player.set("ab-loop-b", "no")
            tools.say("repeat", tr("A-B loop"), tr("Off"))
        case .volumeUp, .volumeDown:
            let up = a == .volumeUp
            volume(by: (shift ? 50 : 5) * (up ? 1 : -1))
            SoundDesk.shared.volume(up: up, app?.settings)
        case .mute:
            SoundDesk.shared.volume(up: true, app?.settings)
            setMuted(!state.muted)
            sayVolume()
        case .subtitles, .subtitlesAlt: cycleSaid(.sub)
        case .subtitlesBack: cycleSaid(.sub, back: true)
        case .audio: cycleSaid(.audio)
        case .subtitlesSmaller, .subtitlesLarger:
            let size = min(max(subtitleLook.size + (a == .subtitlesLarger ? 2 : -2), 16), 120)
            if size != subtitleLook.size { changeLook(["subFontSize": .tidy(size)]) }
            tools.say("textformat.size", tr("Subtitle size"), size.formatted(.number.locale(Locale(identifier: "en"))))
        case .subtitlesEarlier: moveSubtitles(by: shift ? -0.05 : -0.1)
        case .subtitlesLater: moveSubtitles(by: shift ? 0.05 : 0.1)
        case .nextEpisode: step(1)
        case .previousEpisode: step(-1)
        case .previousChannel: live?.previous()
        case .guide: live?.show()
        case .record: live?.toggleRecording()
        case .slower, .faster:
            let to = min(max(speed + (a == .faster ? 0.25 : -0.25), 0.25), 3)
            setSpeed(to)
            tools.say("gauge.with.needle", tr("Speed"), speedText(to))
        case .switchSource: if let live { live.show() } else if request.hasOthers { tools.toggle(.sources, from: .sources); activity() }
        case .episodes: if hasEpisodes { tools.set { tools.episodes.toggle(); if tools.episodes { tools.closePanel() } } }
        case .sleepAtEnd:
            sleep = sleep == .off ? .episodes(1) : .off
            tools.say("moon.fill", tr("Sleep timer"), sleep == .off ? tr("Off") : request.title.isMovie ? tr("End of film") : tr("End of episode"))
        case .reload: reload()
        case .restartServer: restartServer()
        }
        if ![.stats, .console, .shortcuts].contains(a) { activity() }
    }

    /// Escape: what is open, then full screen, then the film.
    func escape() {
        if tools.closeTop() { return }
        if extras.escLeavesFullScreen, Self.isFullScreen { FullScreen.shared.toggle(); return }
        askToLeave()
    }

    func askToLeave() {
        if extras.confirmLeave, live == nil, !awaitingFrame, failure == nil, room?.inLobby != true { tools.set { tools.askLeave = true } } else { close() }
    }

    func leave(remember: Bool = false) {
        if remember { app?.change("playerConfirmLeave", false) }
        close()
    }

    func setLocked(_ on: Bool) {
        tools.set { tools.locked = on; if on { tools.closePanel() } }
        tools.say(on ? "lock.fill" : "lock.open.fill", tr("Controls"), on ? tr("Player controls locked") : tr("Player controls unlocked"))
    }

    func seekSaid(_ by: Double) {
        guard seek(by: by) else { return }
        let far = stepping.map { "\(steps.words)  ·  \(clockText($0))" } ?? "\(by < 0 ? "-" : "+")\(abs(by).formatted())s"
        tools.say(by < 0 ? "backward.fill" : "forward.fill", tr("Seek"), far)
    }

    /// Off the picture until it moves, where it is on the picture: the arrow is every app's.
    static func hidePointer() {
        guard NSApp.isActive, let window, window.frame.contains(NSEvent.mouseLocation) else { return }
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    private func goTo(_ seconds: Double) {
        activity()
        guard go(to: seconds) else { return }
        tools.say(seconds <= 0 ? "backward.end.fill" : "forward.end.fill", tr("Position"), clockText(seconds))
    }

    private func cycleSaid(_ kind: Track.Kind, back: Bool = false) {
        guard let to = cycle(kind, back: back) else { return }
        let name = to.track.map { TrackWords.language($0) } ?? tr("Off")
        if kind == .audio { tools.say("waveform", tr("Audio"), name) }
        else { tools.say(to.track == nil ? "captions.bubble" : "captions.bubble.fill", tr("Subtitles"), name) }
    }
}
