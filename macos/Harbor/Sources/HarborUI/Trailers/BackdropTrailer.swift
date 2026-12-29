import AppKit
import HarborKit
import HarborPlayer
import SwiftUI

/// A trailer in place of a page's backdrop: Home's hero and a title's page (hero.tsx,
/// detail-hero-trailer.tsx). The still picture stays under it and is there again whenever the
/// trailer isn't.
@MainActor
@Observable
final class BackdropTrailer {
    enum Place { case home, title }

    let reel = TrailerReel()
    var muted = true
    /// Seen to its end; the button plays it again.
    var done = false
    /// The pointer is on the page's buttons: the picture gives way to them.
    var held = false { didSet { reel.held = held } }

    var showing: Bool { reel.ready && !held && !done }
}

private struct RunsTrailer: ViewModifier {
    let model: AppModel
    let trailer: BackdropTrailer
    let place: BackdropTrailer.Place
    let title: TitleRef
    let meta: Meta?
    let wanted: Bool
    /// Known here and not to the page, which would be drawn anew as it scrolls.
    @State private var visible = 1.0
    @State private var seen = true

    private struct Ask: Equatable { var title: String; var on: Bool; var known: Bool }

    func body(content: Content) -> some View {
        // Home asks for the title's details itself; a page waits for its own.
        let on = wanted && seen && !CardPreviews.busy.on && visible > 0.12 && (place == .home || meta != nil)
        content
            .onGeometryChange(for: Double.self) { heroShare($0) } action: { visible = $0 }
            .task(id: Ask(title: title.id, on: on, known: meta != nil)) { await run(on) }
            .onChange(of: trailer.muted) { _, m in trailer.reel.player?.setMuted(m) }
            .onChange(of: visible) { _, v in if place == .home { trailer.reel.player?.setVolume(TrailerRules.volume(visible: v) * 100) } }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeOcclusionStateNotification)) { _ in
                seen = NSApp.occlusionState.contains(.visible)
            }
            .onDisappear { leave() }
    }

    private var desk: TrailerDesk { model.extras.trailers }

    private func leave() {
        if place == .home, let at = trailer.reel.state?.position, at > 0 { desk.places[title.id] = at }
        trailer.reel.close()
    }

    private func run(_ on: Bool) async {
        guard on else {
            // The picture comes back first, then the player goes.
            leave()
            return
        }
        switch place {
        case .home:
            desk.sound.follow(setting: model.settings?["heroTrailerAudio"]?.bool == true)
            trailer.muted = desk.sound.muted
            trailer.done = desk.ended.contains(title.id)
        case .title:
            trailer.muted = model.settings?["detailTrailerAudio"]?.bool != true
            trailer.done = false
        }
        guard !trailer.done, (try? await Task.sleep(for: .seconds(place == .home ? 1 : 0.6))) != nil else { return }
        let ids = await desk.candidates(title, meta: meta)
        guard !Task.isCancelled, let feed = await desk.feed(ids), !Task.isCancelled else { return }
        let id = title.id
        trailer.reel.play(feed, start: place == .home ? desk.places[id] : 0, loop: place == .title, muted: trailer.muted,
                          volume: place == .home ? TrailerRules.volume(visible: visible) : 1, fill: true) {
            desk.ended.insert(id)
            desk.places[id] = nil
            withAnimation(.easeInOut(duration: 0.5)) { trailer.done = true }
        }
        // Shown by now; from here on a move means the page is leaving, and its still picture leaves with it.
        while !Task.isCancelled, !trailer.reel.ready { try? await Task.sleep(for: .milliseconds(100)) }
        if place == .title { trailer.reel.player?.hidesWhenMoved = true }
    }
}

extension View {
    func runsTrailer(_ trailer: BackdropTrailer, _ place: BackdropTrailer.Place, model: AppModel, title: TitleRef, meta: Meta? = nil, wanted: Bool) -> some View {
        modifier(RunsTrailer(model: model, trailer: trailer, place: place, title: title, meta: meta, wanted: wanted))
    }
}

/// The moving picture itself.
struct BackdropReel: View {
    let trailer: BackdropTrailer

    var body: some View {
        ZStack {
            if let player = trailer.reel.player {
                PlayerVideoView(player: player)
                    .id(ObjectIdentifier(player))
                    .opacity(trailer.showing ? 1 : 0)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: trailer.showing)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Sound on and off, or the trailer again once it has ended.
struct TrailerSoundButton: View {
    let model: AppModel
    let trailer: BackdropTrailer
    let title: TitleRef
    let place: BackdropTrailer.Place

    var body: some View {
        let shown = trailer.reel.ready && (!trailer.held || trailer.done)
        ZStack {
            if shown {
                Button(action: press) {
                    Image(systemName: icon).font(.system(size: 17, weight: .medium)).contentTransition(.symbolEffect(.replace)).frame(width: 36, height: 36)
                }
                .buttonStyle(BareOnPicture())
                .help(words)
                .accessibilityLabel(words)
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .animation(Motion.quick, value: shown)
        .animation(Motion.quick, value: icon)
    }

    private var icon: String { trailer.done ? "arrow.counterclockwise" : trailer.muted ? "speaker.slash.fill" : "speaker.wave.2.fill" }
    private var words: String { trailer.done ? tr("Replay") : trailer.muted ? tr("Unmute trailer") : tr("Mute trailer") }

    private func press() {
        if trailer.done {
            model.extras.trailers.ended.remove(title.id)
            trailer.done = false
            trailer.reel.again()
            return
        }
        trailer.muted.toggle()
        if place == .home { model.extras.trailers.sound.set(muted: trailer.muted) }
    }
}

/// Only the sign itself, on a picture: nothing behind it but a shadow to be read by.
struct BareOnPicture: ButtonStyle {
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white.opacity(over || configuration.isPressed ? 1 : 0.7))
            .shadow(color: .black.opacity(0.7), radius: 1.5, y: 1)
            .contentShape(Rectangle())
            .onHover { over = $0 }
            .animation(Motion.quick, value: over)
    }
}

/// How much of a page's top is in view, in twentieths: a trailer's sound follows it, and nothing
/// needs it finer.
nonisolated func heroShare(_ g: GeometryProxy) -> Double {
    let share = 1 + Double(g.frame(in: .scrollView).minY) / max(Double(g.size.height), 1)
    return (max(0, min(1, share)) * 20).rounded() / 20
}
