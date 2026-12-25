import AVFAudio
import HarborKit
import HarborPlayer
import SwiftUI
import UIKit

/// What moves the player from outside its page: calls, headphones, and the app's coming and going
/// (keys, the pointer and the window on a Mac).
@MainActor
final class PlayerInput {
    private var watchers: [NSObjectProtocol] = []
    /// Lines with a layout of their own have margins beside a panel (`keepStyled`).
    var styledAside = false

    func start(_ model: PlayerModel) {
        let player = model.player
        player.keepsPlace = { [weak model] in model?.keepPlace() }
        player.windowPlays = { [weak model] in if $0 { model?.run() } else { model?.rest() } }
        player.windowSkips = { [weak model] in model?.go(by: $0) }
        on(AVAudioSession.interruptionNotification, player, Self.interruption)
        on(AVAudioSession.routeChangeNotification, player) { info in
            (info[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue ? .headphonesOut : nil
        }
    }

    nonisolated static func interruption(_ info: [AnyHashable: Any]) -> FilmAudience.Event? {
        guard let kind = (info[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init) else { return nil }
        guard kind == .ended else {
            // No call: what it was heard with is gone, and iOS may never say that this is over.
            let why = (info[AVAudioSessionInterruptionReasonKey] as? UInt).flatMap(AVAudioSession.InterruptionReason.init)
            return why == .routeDisconnected ? .headphonesOut : .callBegan
        }
        return .callEnded(goOn: AVAudioSession.InterruptionOptions(rawValue: info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0).contains(.shouldResume))
    }

    private func on(_ name: Notification.Name, _ player: Player, _ read: @escaping @Sendable ([AnyHashable: Any]) -> FilmAudience.Event?) {
        watchers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak player] n in
            guard let e = read(n.userInfo ?? [:]) else { return }
            DispatchQueue.main.async { player?.hear(e) }
        })
    }

    // MARK: How long the controls stay

    /// Seconds after the last thing done with them.
    static func controlsStay(paused: Bool) -> Double { 4 }

    /// What is open on the controls or has a finger on it. They stay for as long, and the whole time again after it.
    enum Hold: Hashable { case menu, line, volume }
    private(set) var holds: Set<Hold> = []

    func hold(_ what: Hold, _ on: Bool, _ model: PlayerModel) {
        if on { holds.insert(what) } else if holds.remove(what) == nil { return }
        if what == .menu, !on { menuGone = ProcessInfo.processInfo.systemUptime }
        model.activity()
    }

    /// The controls stand there and nothing draws the film down. A finger that was on the line as they went moves nothing any more.
    private(set) var barsUp = false
    func bars(up: Bool, _ model: PlayerModel) {
        barsUp = up
        if !up { lineGone(model) }
    }

    /// Without the line nobody lets go of it: the time would stand still, and hold them for ever.
    func lineGone(_ model: PlayerModel) {
        guard holds.remove(.line) != nil else { return }
        model.scrubbing = nil
        model.lastActivity = Date()
    }

    /// The tap that put a menu away is the menu's: it may reach the film under it too.
    var tapIsMenus: Bool { holds.contains(.menu) || ProcessInfo.processInfo.systemUptime - menuGone < 0.4 }
    private var menuGone = -1.0

    /// A film that rests has its controls up, whoever paused it, till they are tapped away. And controls that leave
    /// by themselves would take what VoiceOver stands on, or an open panel or page of the system's leads back to.
    func tick(_ model: PlayerModel, at now: Date) {
        let rests = model.state.paused && !model.awaitingFrame
        if rests, !rested { model.activity() }
        rested = rests
        if model.controlsShown, rests || !holds.isEmpty || model.panel != nil || !System.isActive || UIAccessibility.isVoiceOverRunning { model.lastActivity = now }
    }
    private var rested = false

    func stop() {
        watchers.forEach(NotificationCenter.default.removeObserver)
        watchers = []
    }
}

extension System {
    /// iOS is asked not to stop the app while `on` says so, for as long as it allows that.
    static func staysAwake(while on: @escaping @MainActor () -> Bool) {
        let held = Held()
        held.id = UIApplication.shared.beginBackgroundTask { held.end() }
        Task {
            while on(), held.id != .invalid { try? await Task.sleep(for: .milliseconds(200)) }
            held.end()
        }
    }
}

@MainActor private final class Held {
    var id = UIBackgroundTaskIdentifier.invalid
    func end() { UIApplication.shared.endBackgroundTask(id); id = .invalid }
}

extension AppModel {
    /// iOS stops an app that is out of sight and silent: not before the film's place has reached the account.
    func staysTillSaved() {
        let held = Held()
        held.id = UIApplication.shared.beginBackgroundTask { held.end() }
        Task {
            await progressSaved()
            held.end()
        }
    }
}

extension PlayerModel {
    /// Kept as the film goes out of sight, not only when it is closed: iOS may end the app before that.
    fileprivate func keepPlace() {
        save()
        appModel?.staysTillSaved()
    }

    /// An HDR film goes to the screen as HDR where that is asked for and the screen can; else it is mapped down.
    func showColors(again: Bool = false) {
        guard state.gamma != nil else { return }
        let headroom = System.window?.screen.potentialEDRHeadroom ?? 1, wanted = state.isHDR && headroom > 1 && extras.showsHDR
        guard wanted != showsHDR || (again && wanted) else { return }
        if wanted != showsHDR { peak = Int(headroom * 100) }
        player.showHDR(wanted, peak: peak)
        settlePeak()
        if !wanted { for (k, v) in extras.toneMapping { player.set(k, v) } }
    }

    private var showsHDR: Bool { player.isHDR }

    /// Brings the film's brightest parts down to what the screen reaches at its brightness of now.
    func settlePeak() {
        settling?.cancel()
        guard showsHDR else { return }
        settling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, !Task.isCancelled, showsHDR, let screen = System.window?.screen else { return }
            let now = Int((screen.currentEDRHeadroom * 10).rounded()) * 10
            guard now != peak, now >= 100 else { return }
            peak = now
            player.set("target-peak", String(now))
        }
    }
}

/// A phone that doesn't dim while a film runs.
@MainActor
final class Awake {
    func keep(_ on: Bool, display: Bool = true) {
        if UIApplication.shared.isIdleTimerDisabled != on { UIApplication.shared.isIdleTimerDisabled = on }
    }
}

/// The film in iOS's own small window.
@MainActor
@Observable
final class PictureInPicture {
    private(set) var on = false
    /// On the phone mpv always draws the second subtitle line.
    let drawsSecond = true
    @ObservationIgnored private weak var model: PlayerModel?

    init(model: PlayerModel) {
        self.model = model
        let player = model.player
        player.windowChanged = { [weak self] in self?.on = $0; self?.changed($0) }
        player.comesBack = { [weak self] in await self?.comeBack() ?? true }
        player.ends = { [weak model] in model?.close() }
    }

    /// Its button: the page goes, and the film stays over the rest of the app.
    func enter() {
        guard let model, !on, !model.awaitingFrame else { return }
        asked = model.player.openWindow()
    }
    @ObservationIgnored private var asked = false

    private func changed(_ on: Bool) {
        guard let model, let app = model.appModel else { return }
        defer { asked = false }
        if on, asked {
            model.tools.closePanel()
            model.player.aside = true
            withAnimation(Motion.film) { app.playingAside = true }
        }
        // Back in any case: the setting may have been changed while the window was there.
        if !on || app.settings?["subShowInPip"]?.bool == false { model.player.set("sub-visibility", on ? "no" : "yes") }
        model.showSecondByPlayer()
    }

    /// Its page is there again before iOS lets the picture fly back into it; false where it isn't.
    private func comeBack() async -> Bool {
        guard let model, let app = model.appModel, app.playingAside else { return true }
        // While it is still going its page is what lies there.
        if !FilmKeeper.shared.pageUp { await Way.shared.closeSheets() }
        model.player.aside = false
        app.playingAside = false
        for _ in 0..<125 where !FilmKeeper.shared.filmSeen { try? await Task.sleep(for: .milliseconds(20)) }
        return FilmKeeper.shared.filmSeen
    }

    /// Asked for a page's film while it is in the window: the same as the window's own way back.
    func leave() {
        guard on, let model else { return }
        Task { _ = await comeBack(); model.player.closeWindow() }
    }

    func end() {
        guard let model else { return }
        model.player.goes()
        model.appModel?.playingAside = false
        FilmKeeper.shared.ended(model)
    }
}
