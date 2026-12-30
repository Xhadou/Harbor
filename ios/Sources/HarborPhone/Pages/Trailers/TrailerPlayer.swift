import AVKit
import HarborKit
import HarborPlayer
import Observation
import SwiftUI

/// The trailer asked for with its button: the system's own player over the page, grown out of the button and back into it.
@MainActor @Observable
public final class TrailerPlayer: NSObject, UIGestureRecognizerDelegate {
    public static let shared = TrailerPlayer()
    @ObservationIgnored private var page: AVPlayerViewController?
    @ObservationIgnored private let book: TrailerBook

    init(book: TrailerBook = .shared) { self.book = book; super.init() }

    /// A trailer is seen any way up; what lies under it stands again as soon as it goes.
    public var ways: UIInterfaceOrientationMask? { page.map { $0.isBeingDismissed ? .portrait : .allButUpsideDown } }

    /// From the press on `button`, or in a menu: looks the trailer up and opens it, or says that it can't be played. Neither once
    /// whoever pressed has gone on, to another page or profile or into a film. `name` is what the page under it calls the title;
    /// `find` says nil where nobody could be asked for its trailers.
    func press(_ title: TitleRef, on name: String, from button: UIView?, _ app: AppModel, _ find: () async -> [String]?) async {
        let who = app.active?.syncId, tab = Way.shared.tab, step = Way.shared.steps[tab]?.last?.id
        func waits() -> Bool {
            page == nil && app.isStillIn(who) && Way.shared.tab == tab && Way.shared.steps[tab]?.last?.id == step && !app.liesUnder
                && (button == nil || button?.window != nil) && System.window?.rootViewController?.presentedViewController?.isBeingDismissed != false
        }
        // A menu leaves no button behind to show that it is at work.
        let sign = button == nil ? app.saysMeanwhile(tr("Loading trailer"), "film", while: waits) : nil
        defer { sign?.cancel() }
        let ids = await find()
        guard waits() else { return }
        guard let ids else { return app.noTrailer([]) }
        guard !ids.isEmpty else { return }
        let a = await book.address(ids)
        guard waits() else { return }
        if let a { open(a, ids, of: title, on: name, from: button, app) } else { app.noTrailer(ids) }
    }

    private func open(_ a: TrailerAddress, _ ids: [String], of title: TitleRef, on name: String, from button: UIView?, _ app: AppModel) {
        guard let under = Self.top else { return }
        TrailerStage.shared.drop()
        // Two sounds at once are none: the film in the small window waits.
        let film = FilmKeeper.shared.model.flatMap { $0.player.state.paused ? nil : $0 }
        film?.player.pause()
        TrailerSound.take(.asked)
        let p = AVPlayer(playerItem: AVPlayerItem(url: a.url)), c = AVPlayerViewController()
        p.isMuted = Quiet.on
        TrailerCount.follow(p)
        c.player = p
        c.allowsPictureInPicturePlayback = false
        // The lock screen is the film's.
        c.updatesNowPlayingInfoCenter = false
        c.modalPresentationStyle = .fullScreen
        // VoiceOver presses the X without touching it, which `closes` would miss.
        c.preferredTransition = button == nil || System.reducesMotion || UIAccessibility.isVoiceOverRunning ? .crossDissolve : .zoom { [weak button] _ in button }
        let touches = UITapGestureRecognizer()
        touches.delegate = self
        c.view.addGestureRecognizer(touches)
        page = c
        app.showTrailer(TrailerRequest(title: title, ids: ids))
        under.present(c, animated: true)
        p.play()
        Task {
            await follow(c, p, a, ids, name, app)
            if let film, film === FilmKeeper.shared.model { film.player.play() }
        }
    }

    private func follow(_ c: AVPlayerViewController, _ p: AVPlayer, _ a: TrailerAddress, _ ids: [String], _ name: String, _ app: AppModel) async {
        let broken = await fails(p, a, ids, on: name) { c.presentingViewController != nil && app.trailer != nil }
        // Whoever is closing it needn't be told that it wouldn't have played.
        let left = c.isBeingDismissed
        await goes(c)
        let told = broken && !left && app.trailer != nil
        p.pause()
        c.player = nil
        page = nil
        TrailerSound.give()
        TrailerStage.shared.free()
        app.closeTrailer()
        stand()
        if told, !app.liesUnder { app.noTrailer(ids) }
    }

    /// Runs until it is over, no longer `up`, or turns out not to play, which alone is true: an address may also say nothing at all,
    /// or stop midway.
    func fails(_ p: AVPlayer, _ first: TrailerAddress, _ ids: [String], on name: String, _ patience: Patience = Patience(), while up: @MainActor () -> Bool) async -> Bool {
        let begun = p.currentItem
        var last = begun, wait = patience.anew
        // Looked for beside it: it can be closed meanwhile, and nobody waits for the answer then.
        var second: Task<Void, Never>?
        defer { second?.cancel() }
        while up(), !Task.isCancelled {
            // A second address was looked for, and there is none.
            guard let i = p.currentItem else { return true }
            if i !== last { last = i; wait = patience.anew }
            let at = i.currentTime().seconds, length = i.duration.seconds
            if length.isFinite, length > 0, p.timeControlStatus != .playing, at >= length - 0.3 { TrailerStage.shared.saw(name); return false }
            // Paused by hand only once there was something to pause.
            if i.status != .failed, wait.goesOn(at: at, held: i.status == .readyToPlay && p.timeControlStatus == .paused) {
                // Only slow: it stays.
                second?.cancel()
                second = nil
            } else if i.status == .failed || wait.isOver() {
                guard i === begun, i.status == .failed || !wait.begun else { return true }
                if second == nil {
                    second = Task { [book] in
                        let next = await book.another(for: first, ids)
                        guard !Task.isCancelled else { return }
                        p.replaceCurrentItem(with: next.map { AVPlayerItem(url: $0.url) })
                        p.play()
                    }
                }
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    /// Told by the page under it, so that a menu open over it goes as well. One that is on its way already may never say
    /// that it is gone: it is let go of after a second.
    private func goes(_ c: UIViewController) async {
        if !c.isBeingDismissed { c.presentingViewController?.dismiss(animated: true) }
        for _ in 0..<50 where c.presentingViewController != nil { try? await Task.sleep(for: .milliseconds(20)) }
        // Held by a finger that may still put it back: it goes once that lets go.
        if c.presentingViewController != nil { Task { while let under = c.presentingViewController { if !c.isBeingDismissed { under.dismiss(animated: false) }; try? await Task.sleep(for: .milliseconds(100)) } } }
    }

    /// The player's own X puts its controls away and then stays where it is when the page came with a zoom:
    /// it is told once more. Nothing else is done with its touches.
    public func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if let x = touch.view as? UIControl, x.accessibilityIdentifier == "Close Button" { x.addTarget(self, action: #selector(closes), for: .touchUpInside) }
        return false
    }
    @objc private func closes() { Task { if let page, !page.isBeingDismissed { page.presentingViewController?.dismiss(animated: true) } } }

    /// Back the way the app stands, where the phone was turned for it.
    private func stand() {
        guard let w = System.window, let scene = w.windowScene else { return }
        w.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        if scene.effectiveGeometry.interfaceOrientation.isLandscape { scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) }
    }

    private static var top: UIViewController? {
        var top = System.window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}

/// How long a trailer may stand still: until its first picture, and once it has begun.
struct Patience {
    let first: Duration, midway: Duration
    private(set) var begun = false
    private var last = 0.0, since = ContinuousClock.now

    init(first: Duration = .seconds(10), midway: Duration = .seconds(15)) { self.first = first; self.midway = midway }

    /// For another address, from now.
    var anew: Patience { Patience(first: first, midway: midway) }

    /// It has moved since it was last looked at, or is `held`: paused by whoever watches.
    mutating func goesOn(at place: Double, held: Bool, _ now: ContinuousClock.Instant = .now) -> Bool {
        let moved = place.isFinite && place != last
        if moved { last = place; begun = begun || place > 0 }
        if moved || held { since = now }
        return moved || held
    }

    func isOver(_ now: ContinuousClock.Instant = .now) -> Bool { now - since > (begun ? midway : first) }
}

extension AppModel {
    /// Says it until the task is cancelled or `still` no longer holds, and not at all where that is only a moment.
    func saysMeanwhile(_ text: String, _ symbol: String, while still: @escaping @MainActor () -> Bool) -> Task<Void, Never> {
        Task {
            guard (try? await Task.sleep(for: .milliseconds(400))) != nil, !Task.isCancelled, still() else { return }
            let s = Saying(text: text, symbol: symbol)
            withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { saying = s }
            System.announce(text)
            while !Task.isCancelled, still() { try? await Task.sleep(for: .milliseconds(100)) }
            if saying == s { withAnimation(Motion.pick(Motion.close, reduce: reduceMotion)) { saying = nil } }
        }
    }

    /// Said once, and a grown-up may see it where it is kept.
    func noTrailer(_ ids: [String]) {
        let there = active?.kid == true ? nil : ids.first.flatMap { URL(string: "https://www.youtube.com/watch?v=\($0)") }
        desk.question = Question(title: tr("This trailer can't be played right now."), text: "", action: there.map { _ in tr("Open on YouTube") }, dismiss: tr("OK")) { if let there { System.open(there) } }
    }
}

/// Under Play. It is at work until the trailer opens, and leaves only where there is known to be none.
struct TrailerButton: View {
    let desk: TitleDesk
    @Environment(AppModel.self) private var app
    @State private var opens = false

    var body: some View {
        Button {
            guard !opens else { return }
            withAnimation(Motion.quick) { opens = true }
            Task {
                await TrailerPlayer.shared.press(desk.title.ref, on: desk.title.asked, from: desk.trailerFrom, app) { await desk.pressTrailer(app) }
                withAnimation(Motion.quick) { opens = false }
            }
        } label: { ActLabel(symbol: "film", words: tr("Trailer"), busy: desk.seeksTrailer || opens).background { TrailerFrom(desk: desk) } }
    }
}

/// "Trailer" in a title's menu, under what plays it or opens its page. It keeps its place while it isn't known whether there is one,
/// so that nothing moves under the thumb, and is left out the next time where there is none.
struct TrailerDeed: View {
    let title: TitleRef
    @Environment(AppModel.self) private var app

    var body: some View {
        let ids = TrailerStage.shared.known(title, app)
        if ids != [] { Button(tr("Trailer"), systemImage: "film") { Task { await TrailerPlayer.shared.press(title, on: title.id, from: nil, app) { ids } } }.disabled(ids == nil) }
    }
}

/// Where the button is, for the player to grow out of.
private struct TrailerFrom: UIViewRepresentable {
    let desk: TitleDesk
    func makeUIView(context: Context) -> UIView { let v = UIView(); v.isUserInteractionEnabled = false; desk.trailerFrom = v; return v }
    func updateUIView(_ v: UIView, context: Context) {}
}

/// The one line trailers have in Settings, on the page that holds playback.
struct TrailerSettings: View {
    @Environment(AppModel.self) private var app
    @State private var choice = TrailerChoice.shared

    var body: some View {
        let mode = choice.mode(app)
        Section {
            Picker(tr("Trailers while browsing"), selection: Binding { mode } set: { choice.set($0, app) }) { ForEach(TrailerMode.allCases, id: \.self) { Text($0.words).tag($0) } }
            if mode != .off { Toggle(tr("Also on mobile data"), isOn: Binding { choice.mobile(app) } set: { choice.set(mobile: $0, app) }) }
        }
        .animation(Motion.quick, value: mode)
    }
}
