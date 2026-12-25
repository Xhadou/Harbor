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

    enum Outcome { case opened, left, none }

    /// The first of these that can be had; `name` is what the page under it calls the title. `none`: it can't be played, and whoever pressed is to be told.
    func open(_ ids: [String], of title: TitleRef, on name: String, from button: UIView?, _ app: AppModel) async -> Outcome {
        guard page == nil else { return .left }
        guard let a = await book.address(ids) else { return .none }
        // Gone back meanwhile, or on to something else.
        guard page == nil, !app.liesUnder, button?.window != nil, let under = Self.top else { return .left }
        TrailerStage.shared.drop()
        // Two sounds at once are none: the film in the small window waits.
        let film = FilmKeeper.shared.model.flatMap { $0.player.state.paused ? nil : $0 }
        film?.player.pause()
        TrailerSound.take(.asked)
        let p = AVPlayer(playerItem: AVPlayerItem(url: a.url)), c = AVPlayerViewController()
        p.isMuted = Quiet.on
        c.player = p
        c.allowsPictureInPicturePlayback = false
        // The lock screen is the film's.
        c.updatesNowPlayingInfoCenter = false
        c.modalPresentationStyle = .fullScreen
        // VoiceOver presses the X without touching it, which `closes` would miss.
        c.preferredTransition = System.reducesMotion || UIAccessibility.isVoiceOverRunning ? .crossDissolve : .zoom { [weak button] _ in button }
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
        return .opened
    }

    /// Until it is closed, over, or turns out not to play.
    private func follow(_ c: AVPlayerViewController, _ p: AVPlayer, _ first: TrailerAddress, _ ids: [String], _ name: String, _ app: AppModel) async {
        var a: TrailerAddress? = first, broken = false
        while c.presentingViewController != nil, app.trailer != nil {
            if let i = p.currentItem {
                if i.status == .failed {
                    // Once more, with a fresh address.
                    let next = a.map { $0 == first } == true ? await book.another(for: first, ids) : nil
                    a = next
                    if let next { p.replaceCurrentItem(with: AVPlayerItem(url: next.url)); p.play() } else { broken = true; break }
                }
                let length = i.duration.seconds
                if length.isFinite, length > 0, p.timeControlStatus != .playing, i.currentTime().seconds >= length - 0.3 { TrailerStage.shared.saw(name); break }
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        await goes(c)
        p.pause()
        c.player = nil
        page = nil
        TrailerSound.give()
        TrailerStage.shared.free()
        app.closeTrailer()
        stand()
        if broken { app.noTrailer(ids) }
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

extension AppModel {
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
            Task {
                guard let ids = await desk.pressTrailer(app) else { return app.noTrailer([]) }
                guard !ids.isEmpty, !opens else { return }
                withAnimation(Motion.quick) { opens = true }
                let how = await TrailerPlayer.shared.open(ids, of: desk.title.ref, on: desk.title.asked, from: desk.trailerFrom, app)
                withAnimation(Motion.quick) { opens = false }
                if how == .none { app.noTrailer(ids) }
            }
        } label: { ActLabel(symbol: "film", words: tr("Trailer"), busy: desk.seeksTrailer || opens).background { TrailerFrom(desk: desk) } }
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
