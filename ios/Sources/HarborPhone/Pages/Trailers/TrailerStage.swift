import AVFoundation
import HarborKit
import HarborPlayer
import Observation
import SwiftUI

/// The one trailer that plays by itself, in place of a picture: Home's big one, or the one of a title's page. The still
/// picture stays under it and is there again whenever the trailer isn't.
@MainActor @Observable
final class TrailerStage {
    static let shared = TrailerStage()

    /// Which picture it plays in the place of: among a page's slides also which one, as a title comes round again.
    struct Spot: Hashable { var place: UUID; var title: String; var slide = 0 }

    private(set) var spot: Spot?
    private(set) var player: AVPlayer?
    /// There is a picture to show, not only a wait.
    private(set) var seen = false
    /// How far it is enlarged for its black bars to be cut off.
    private(set) var zoom: CGFloat = 1
    /// What the sound sign was last pressed to; until then the setting says. Forgotten with that setting, and with the profile.
    private(set) var loud: Bool?
    /// The place one is being looked for, or waits a moment, for: its picture is given that time.
    private(set) var awaited: Spot?
    @ObservationIgnored private var turns = 0
    /// How much of it has gone by, 0 to 1.
    private(set) var done = 0.0
    /// Seen to the end: not played again by itself.
    private(set) var ended: Set<String> = []
    /// One that was asked for is open: it alone plays.
    @ObservationIgnored private var yields = false
    /// Where it stopped, to go on there.
    @ObservationIgnored private var places: [String: Double] = [:]
    @ObservationIgnored private var finder: (app: Weak, finder: TrailerFinder)?
    @ObservationIgnored private let book: TrailerBook
    private final class Weak { weak var app: AppModel?; init(_ a: AppModel) { app = a } }

    init(book: TrailerBook = .shared) { self.book = book }

    func shows(_ s: Spot?) -> Bool { s != nil && spot == s && seen }

    /// A title's trailers on YouTube, best first. A child gets those of titles for its age.
    func ids(_ t: TitleRef, _ app: AppModel) async -> [String] { await ask(t, app) ?? [] }

    /// Nil where there may be some but nobody could be asked.
    private func ask(_ t: TitleRef, _ app: AppModel) async -> [String]? {
        if finder?.app.app !== app { finder = (Weak(app), TrailerFinder(app: app)); asking = [:] }
        guard let finder = finder?.finder else { return nil }
        let key = Asking(asked: Asked(who: app.active?.syncId, viewer: Viewer(app.active), title: t.id), key: app.key("tmdbKey"))
        // Goes on when whoever asked has gone: a slow answer would never be had by one that turns away after some seconds.
        let task = asking[key] ?? Task { await finder.ask(t) }
        asking[key] = task
        let got = await task.value
        if asking[key] == task { asking[key] = nil }
        return got
    }
    private struct Asking: Hashable { let asked: Asked, key: String? }
    @ObservationIgnored private var asking: [Asking: Task<[String]?, Never>] = [:]

    /// Looked for ahead of time: it begins as soon as its picture has come to rest.
    func ready(_ t: TitleRef, _ app: AppModel) async {
        let ids = await ids(t, app)
        if !Task.isCancelled, !ids.isEmpty { _ = await book.address(ids) }
    }

    /// What the menus found out. A child whose age was changed is somebody else.
    private struct Asked: Hashable { let who: String?, viewer: Viewer, title: String }
    private var found: [Asked: [String]] = [:]
    /// Not observed: an open menu stays as it is. Each with the TMDB key it was asked under: with another there may be one.
    @ObservationIgnored private var none: [Asked: String?] = [:]
    @ObservationIgnored private var asks: Set<Asked> = []

    /// A title's trailers for its menu; nil while that isn't known, which this sees to.
    func known(_ t: TitleRef, _ app: AppModel) -> [String]? {
        let key = Asked(who: app.active?.syncId, viewer: Viewer(app.active), title: t.id)
        if let had = found[key] { return had }
        let tmdbKey = app.key("tmdbKey")
        if none[key] == .some(tmdbKey) { return [] }
        if asks.insert(key).inserted {
            Task {
                let ids = await ask(t, app)
                asks.remove(key)
                if ids == [] { none.updateValue(tmdbKey, forKey: key) } else if let ids { found[key] = ids }
            }
        }
        return nil
    }

    func forget() { loud = nil }

    /// Seen to its end, here or in the player.
    func saw(_ title: String) { ended.insert(title); places[title] = nil }

    /// Its picture was turned away: when it comes round again, so does the trailer.
    func again(_ title: String) { ended.remove(title) }

    /// The sign at the picture's edge.
    func sound(_ on: Bool) {
        loud = on
        guard let player else { return }
        // Pressed for: heard like a film, also where the phone is switched to silent.
        TrailerSound.take(on ? .asked : .aside)
        player.isMuted = Quiet.on || !on
        if on { player.volume = 1 }
    }

    /// Runs until the trailer is over, or the task is ended: then the picture is back and the player gone.
    func play(in s: Spot, after rest: Duration, loud usual: Bool, cellular: Bool = false, _ ids: () async -> [String]) async {
        guard !ended.contains(s.title) else { return }
        turns += 1
        let mine = turns
        awaited = s
        defer { if turns == mine { awaited = nil } }
        guard (try? await Task.sleep(for: rest)) != nil else { return }
        let ids = await ids()
        guard !Task.isCancelled, !ids.isEmpty, var a = await book.address(ids), !Task.isCancelled, !yields else { return }
        if spot != nil { close() }
        spot = s
        defer { if spot == s { close() } }
        for turn in 0..<2 {
            switch await show(a, s, loud: loud ?? usual, cellular: cellular) {
            case .over: saw(s.title); return
            case .left: return
            case .broken:
                guard turn == 0, let other = await book.another(for: a, ids), !Task.isCancelled, !yields else { return }
                a = other
            }
        }
    }

    private enum End { case over, left, broken }

    private func show(_ a: TrailerAddress, _ s: Spot, loud: Bool, cellular: Bool) async -> End {
        // One that plays by itself costs no mobile data unless that was allowed, also where Wi-Fi is weak.
        let item = AVPlayerItem(asset: AVURLAsset(url: a.url, options: [AVURLAssetAllowsCellularAccessKey: cellular])), gauge = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 160, kCVPixelBufferHeightKey as String: 90,
        ])
        item.preferredForwardBufferDuration = 10
        item.preferredMaximumResolution = CGSize(width: 1920, height: 1080)
        item.preferredMaximumResolutionForExpensiveNetworks = CGSize(width: 1280, height: 720)
        item.add(gauge)
        TrailerSound.take(self.loud == true ? .asked : .aside)
        let p = AVPlayer(playerItem: item)
        p.isMuted = Quiet.on || !loud
        TrailerCount.follow(p)
        p.allowsExternalPlayback = false
        // A page left lying goes dark as any other.
        p.preventsDisplaySleepDuringVideoPlayback = false
        zoom = 1; seen = false; done = 0; player = p

        let tick = Duration.milliseconds(80)
        func wait(_ most: Double, _ done: () -> Bool) async -> End? {
            for _ in 0..<Int(most / 0.08) {
                guard player === p else { return .left }
                if done() { return nil }
                if item.status == .failed { return .broken }
                guard (try? await Task.sleep(for: tick)) != nil else { return .left }
            }
            return .broken
        }
        if let e = await wait(10, { item.status == .readyToPlay }) { return e }
        let length = item.duration.seconds, from = places[s.title] ?? TrailerRules.start(duration: length.isFinite ? length : 0)
        if from > 0 { await p.seek(to: CMTime(seconds: from, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: CMTime(seconds: 2, preferredTimescale: 1)) }
        guard !Task.isCancelled, player === p else { return .left }
        p.play()
        // Measured before it is seen: it isn't enlarged before anybody's eyes.
        var bar: Double?, tries = 0
        if let e = await wait(10, {
            let at = gauge.itemTime(forHostTime: CACurrentMediaTime())
            guard gauge.hasNewPixelBuffer(forItemTime: at), let b = gauge.copyPixelBuffer(forItemTime: at, itemTimeForDisplay: nil) else { return false }
            tries += 1
            bar = BlackBars.share(BlackBars.lines(b))
            return bar != nil || tries > 12
        }) { return e }
        item.remove(gauge)
        zoom = BlackBars.zoom(bar)
        seen = true
        awaited = nil
        var stuck = 0
        while !Task.isCancelled, player === p {
            let now = p.currentTime().seconds
            if now.isFinite {
                places[s.title] = now
                if length.isFinite, length > 0 { withAnimation(.linear(duration: 0.25)) { done = min(1, max(0, now / length)) } }
            }
            if item.status == .failed { return .broken }
            if length.isFinite, now >= length - 0.4 { return .over }
            // Its network went: the picture is better than a trailer that stands still.
            stuck = p.timeControlStatus == .playing ? 0 : stuck + 1
            if stuck > 20 { return .left }
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { break }
        }
        return .left
    }

    /// Gone at once, and none starts until `free`: the one asked for comes over it, and two never play.
    func drop() {
        yields = true
        player?.pause(); player?.replaceCurrentItem(with: nil)
        player = nil; spot = nil; going = nil; seen = false
    }

    func free() { yields = false }

    private func close() {
        let gone = player
        withAnimation(.easeInOut(duration: 0.45)) { seen = false }
        gone?.isMuted = true
        let was = spot
        spot = nil
        going = was
        Task {
            // It moves on, silent, while it fades.
            try? await Task.sleep(for: .milliseconds(500))
            gone?.pause()
            gone?.replaceCurrentItem(with: nil)
            if going == was { going = nil }
            if gone != nil, player === gone { player = nil; TrailerSound.give() }
        }
    }
    /// Fading out of this one.
    private(set) var going: Spot?
    func holds(_ s: Spot) -> Bool { player != nil && (spot == s || going == s) }
}

extension EnvironmentValues {
    /// The big picture of this page may become its title's trailer.
    @Entry var heroPlays = false
}

/// The phone has one sound for all its apps, and whoever takes it stops the others.
@MainActor
enum TrailerSound {
    /// `aside`: beside music, a call, or a film, and never instead of them. `asked`: somebody pressed for it.
    enum Kind { case aside, asked }
    private static var before: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    private static var asked = false

    static func take(_ k: Kind) {
        guard !Quiet.on else { return }
        let s = AVAudioSession.sharedInstance()
        if before == nil { before = (s.category, s.mode, s.categoryOptions) }
        if k == .asked { try? s.setCategory(.playback, mode: .moviePlayback) } else { try? s.setCategory(.ambient, mode: .default, options: .mixWithOthers) }
        // The session stays on while anything plays: switching it off would halt that too.
        asked = asked || k == .asked
    }

    /// Nothing of it plays any more: the sound is as it was, and music that was stopped may go on.
    static func give() {
        guard let b = before else { return }
        let stopped = asked
        (before, asked) = (nil, false)
        // A film that waits in the small window goes on with it, and one that has begun meanwhile made it its own.
        guard FilmKeeper.shared.model == nil else { return }
        if stopped { quiet() }
        try? AVAudioSession.sharedInstance().setCategory(b.0, mode: b.1, options: b.2)
    }

    private static func quiet() { Task.detached { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) } }
}

// MARK: On the page

/// The moving picture itself, in its picture's place.
struct TrailerBehind: View {
    let spot: TrailerStage.Spot
    @State private var stage = TrailerStage.shared

    var body: some View {
        ZStack {
            if stage.holds(spot), let p = stage.player {
                Color.black.overlay { TrailerLayer(player: p).scaleEffect(stage.zoom) }.clipped().opacity(stage.shows(spot) ? 1 : 0).id(ObjectIdentifier(p))
            }
        }
        .animation(.easeInOut(duration: 0.7), value: stage.shows(spot))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct TrailerLayer: UIViewRepresentable {
    let player: AVPlayer
    final class Screen: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var shows: AVPlayerLayer? { layer as? AVPlayerLayer }
    }
    func makeUIView(context: Context) -> Screen { let v = Screen(); v.shows?.videoGravity = .resizeAspectFill; v.shows?.player = player; return v }
    func updateUIView(_ v: Screen, context: Context) { if v.shows?.player !== player { v.shows?.player = player } }
    static func dismantleUIView(_ v: Screen, coordinator: ()) { v.shows?.player = nil }
}

/// Sound on and off: only the sign itself, on the picture, for as long as there is something to hear.
struct TrailerSign: View {
    let spot: TrailerStage.Spot?
    @Environment(AppModel.self) private var app
    @State private var stage = TrailerStage.shared

    var body: some View {
        let on = stage.loud ?? (TrailerChoice.shared.mode(app) == .sound), shown = stage.shows(spot)
        ZStack {
            if shown {
                Button { stage.sound(!on) } label: {
                    Image(systemName: on ? "speaker.wave.2.fill" : "speaker.slash.fill").font(.callout.weight(.medium)).foregroundStyle(.white.opacity(0.85))
                        .shadow(color: .black.opacity(0.6), radius: 3, y: 1).contentTransition(.symbolEffect(.replace)).frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.sinks).accessibilityLabel(on ? tr("Mute trailer") : tr("Unmute trailer")).transition(.opacity)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1).animation(Motion.quick, value: shown).animation(Motion.quick, value: on)
    }
}

/// Plays a title's trailer in the place of its picture once the page has come to rest.
private struct PlaysTrailer: ViewModifier {
    let title: TitleRef?
    let spot: TrailerStage.Spot?
    let after: Duration
    /// The picture is on screen, in front and left alone, as far as its page knows.
    let rests: Bool
    /// The one that may follow.
    let next: TitleRef?
    var card = false
    let ids: (() async -> [String])?
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.accessibilityVoiceOverEnabled) private var spoken
    @Environment(\.scenePhase) private var scene

    private struct Ask: Equatable { var spot: TrailerStage.Spot?; var on: Bool }
    private struct Early: Equatable { var titles: [String]; var on: Bool }

    func body(content: Content) -> some View {
        let phone = PhoneState.shared, choice = TrailerChoice.shared, mode = choice.mode(app), net = DownloadNet.shared.way
        let leave = TrailerLeave(mode: mode, net: net, mobile: choice.mobile(app), spent: net == .mobile && app.extras.usage.limitState == .over, rests: rests && scene == .active && !app.liesUnder(card: card),
                                 still: still, spoken: spoken, saving: phone.saving, calling: phone.calling, film: app.playback != nil)
        var early = leave
        early.rests = scene == .active
        return content
            .task(id: Early(titles: [title, next].compactMap { $0?.id }, on: early.given && spot != nil && ids == nil)) {
                guard early.given, spot != nil, ids == nil else { return }
                for t in [title, next] { if let t, !Task.isCancelled { await TrailerStage.shared.ready(t, app) } }
            }
            .task(id: Ask(spot: spot, on: leave.given)) {
                guard leave.given, let title, let spot else { return }
                await TrailerStage.shared.play(in: spot, after: after, loud: mode == .sound, cellular: choice.mobile(app)) {
                    if let ids { await ids() } else { await TrailerStage.shared.ids(title, app) }
                }
            }
            .onChange(of: DownloadNet.shared.way) { TrailerBook.shared.moved() }
    }
}

extension View {
    func playsTrailer(_ t: TitleRef?, in spot: TrailerStage.Spot?, after: Duration, rests: Bool, next: TitleRef? = nil, card: Bool = false, ids: (() async -> [String])? = nil) -> some View {
        modifier(PlaysTrailer(title: t, spot: spot, after: after, rests: rests, next: next, card: card, ids: ids))
    }
}
extension AppModel {
    /// Something stands in the tabs' place, as who is watching or a child's limit do, or lies over them: a PIN's page, a sheet, a question, a film, a trailer.
    var liesUnder: Bool { liesUnder(card: false) }

    /// `card`: asked for a swipeable card, which itself lies over the pages.
    func liesUnder(card: Bool) -> Bool {
        phase != .main || center.asksPin || center.asksParent || CurfewCount(self).isUp || covered || desk.question != nil || Way.shared.settings != nil || Way.shared.editing != nil
            || (card ? pages.last?.isSources == true : !pages.isEmpty || Way.shared.deck != nil)
    }
}
