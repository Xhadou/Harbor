import AppKit
import HarborKit
import HarborPlayer
import Observation
import SwiftUI

/// The poster that has opened into its wide picture and trailer, of one page of cards.
@MainActor
@Observable
final class CardPreviews {
    private(set) var open: CardID?
    private(set) var resumes = false
    let reel = TrailerReel()
    private(set) var ended = false
    private(set) var muted = true
    /// The trailer gives its place back to the picture, and its sound goes with it.
    private(set) var leaving = false
    @ObservationIgnored weak var model: AppModel?
    /// The titles of the rows whose posters may open.
    @ObservationIgnored var rows: [String: [TitleRef]] = [:]
    /// A row whose cards don't open as a poster does.
    struct Kind {
        let title: (String) -> TitleRef?
        /// A trailer plays on it.
        var plays = true
        /// What the trailer is of, where that has to be found first.
        var film: ((String) async -> TitleRef?)?
    }
    @ObservationIgnored var kinds: [String: Kind] = [:]
    @ObservationIgnored private var waiting: (id: CardID, task: Task<Void, Never>)?
    @ObservationIgnored private var closing: Task<Void, Never>?
    @ObservationIgnored private var closed: Date?
    @ObservationIgnored private var fading: Task<Void, Never>?

    static let opening = Animation.timingCurve(0.4, 0, 0.2, 1, duration: 0.68)
    static let shutting = Animation.timingCurve(0.3, 0, 0.1, 1, duration: 0.56)

    /// A page's own trailer waits while a card has one.
    @MainActor @Observable final class Busy { fileprivate(set) var on = false }
    static let busy = Busy()

    private func title(_ id: CardID) -> TitleRef? { kinds[id.row].map { $0.title(id.item) } ?? rows[id.row]?.first { $0.id == id.item } }

    func focus(_ id: CardID?, keys: Bool) {
        guard let model else { return }
        if let id, id == open { closing?.cancel(); closing = nil; return }
        waiting?.task.cancel()
        waiting = nil
        let next = id.flatMap(title)
        if open != nil {
            // The way from one card to the next crosses a gap: coming back within it changes nothing.
            if next != nil { close() } else {
                closing?.cancel()
                closing = Task { guard (try? await Task.sleep(for: CardPreviewRules.leave)) != nil else { return }; close() }
            }
        }
        guard let id, let next else { return }
        let kind = kinds[id.row]
        guard kind != nil || next.type == "movie" || next.type == "series" else { return }
        let trailers = model.flag("cardPreviews"), atOnce = keys && kind == nil && model.flag("posterBackdropExpansion"), plays = kind?.plays ?? true
        guard trailers || atOnce, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let wait = atOnce ? .milliseconds(180) : CardPreviewRules.wait(since: open != nil ? 0 : closed.map { Date().timeIntervalSince($0) })
        waiting = (id, Task { [weak self] in
            let found = Task { () -> TrailerFeed? in
                guard trailers, plays, (try? await Task.sleep(for: CardPreviewRules.lookup)) != nil else { return nil }
                if let art = next.backdrop, kind == nil || kind?.film != nil { ImageCache.shared.prefetch([art], pixels: ImageCache.bucket(1280)) }
                var next = next
                if let find = kind?.film { guard let film = await find(id.item) else { return nil }; next = film }
                let t = await model.browse?.resolved(next) ?? next
                return await model.extras.trailers.feed(model.extras.trailers.candidates(t))
            }
            defer { if Task.isCancelled { found.cancel() } }
            guard (try? await Task.sleep(for: wait)) != nil, let self, model.playback == nil, model.desk.dialog == nil, NSApp.isActive || keys else { found.cancel(); return }
            resumes = model.home.continueWatching.contains { $0.title.id == next.id || $0.title.id == model.browse?.ids.imdb(next.id) }
            ended = false
            closing?.cancel()
            closing = nil
            withAnimation(Self.opening) { open = id }
            Self.busy.on = plays
            try? await Task.sleep(for: .milliseconds(680))
            guard !Task.isCancelled, open == id, let feed = await found.value, !Task.isCancelled, open == id else { found.cancel(); return }
            muted = model.extras.trailers.sound.muted
            gone()
            reel.play(feed, start: nil, loop: false, muted: muted, fill: true) { [weak self] in
                withAnimation(.easeInOut(duration: 0.28)) { self?.ended = true }
            }
        })
    }

    func close() {
        closing?.cancel()
        closing = nil
        guard open != nil else { return }
        fade()
        closed = Date()
        Self.busy.on = false
        withAnimation(Self.shutting) { open = nil }
    }

    /// The trailer goes over a quarter of a second, not from one frame to the next.
    private func fade() {
        fading?.cancel()
        guard let player = reel.player, reel.ready, !ended else { leaving = false; return reel.close() }
        leaving = true
        let heard = !muted
        fading = Task { [weak self] in
            let steps = 7
            for i in 1...steps {
                if heard { player.setVolume(100 * Double(steps - i) / Double(steps)) }
                guard (try? await Task.sleep(for: CardPreviewRules.out / steps)) != nil else { return }
            }
            self?.gone()
        }
    }

    private func gone() { fading?.cancel(); fading = nil; reel.close(); leaving = false }

    /// The page is left, or something plays.
    func stop() { waiting?.task.cancel(); waiting = nil; close(); gone() }

    func sound() {
        muted.toggle()
        model?.extras.trailers.sound.set(muted: muted)
        reel.player?.setMuted(muted)
    }
}

/// What stands over a poster while it is open: the wide picture, then the trailer.
struct PreviewPicture: View {
    /// Nil where the card's own picture is as wide already.
    let art: String?
    let previews: CardPreviews
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let playing = previews.reel.ready && !previews.ended && !previews.leaving
        ZStack {
            if let art { CardPicture(art, width: width, height: height) }
            if let player = previews.reel.player {
                PlayerVideoView(player: player).id(ObjectIdentifier(player)).opacity(playing ? 1 : 0)
            }
        }
        .animation(.easeInOut(duration: playing ? 0.4 : 0.28), value: playing)
        .frame(width: width, height: height)
        .overlay(alignment: .topTrailing) {
            if playing {
                Button { previews.sound() } label: {
                    Image(systemName: previews.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").font(.system(size: 14, weight: .medium)).contentTransition(.symbolEffect(.replace)).frame(width: 28, height: 28)
                }
                .buttonStyle(BareOnPicture()).padding(6)
                .help(previews.muted ? tr("Unmute trailer") : tr("Mute trailer")).accessibilityLabel(previews.muted ? tr("Unmute trailer") : tr("Mute trailer"))
                .transition(.opacity)
            }
        }
        .accessibilityHidden(!playing)
    }
}

/// Play and the title's page, beside the name of an open card.
struct PreviewButtons: View {
    let title: TitleRef
    let previews: CardPreviews

    var body: some View {
        HStack(spacing: 8) {
            // An anime's episodes are picked on its page.
            if !CardDesk.isAnime(title.id) {
                Button { go { $0.playPreviewed(title) } } label: { Label(previews.resumes ? tr("Resume") : tr("Play"), systemImage: "play.fill") }
                    .buttonStyle(PreviewButton(main: true))
            }
            Button { go { $0.open(title) } } label: { Label(tr("More info"), systemImage: "info.circle") }.buttonStyle(PreviewButton(main: false))
        }
        .fixedSize()
    }

    private func go(_ act: (AppModel) -> Void) {
        guard let m = previews.model else { return }
        previews.stop()
        act(m)
    }
}

struct PreviewButton: ButtonStyle {
    let main: Bool
    /// Over a picture, where the page's own fill can't be seen.
    var onArt = false
    @Environment(\.isEnabled) private var enabled
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(main ? Theme.canvas : Theme.ink)
            .padding(.horizontal, 13).frame(height: 30)
            .background(main ? AnyShapeStyle(Theme.ink) : onArt ? AnyShapeStyle(.white.opacity(over ? 0.24 : 0.16)) : AnyShapeStyle(over ? Theme.fillHover : Theme.fill), in: .capsule)
            .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
            .onHover { over = $0 }
            .animation(Motion.quick, value: over)
    }
}

extension AppModel {
    /// Play from a card: the place it was left at, a film, or a show's page for the episode.
    func playPreviewed(_ t: TitleRef) {
        let other = browse?.ids.imdb(t.id)
        if let item = home.continueWatching.first(where: { $0.title.id == t.id || $0.title.id == other }) { return resume(item) }
        if t.isMovie { playTitle(t) } else { open(t) }
    }
}
