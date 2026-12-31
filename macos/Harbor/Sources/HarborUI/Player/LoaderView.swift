import HarborKit
import QuartzCore
import SwiftUI

/// Before the first frame (cinematic-player-loader.tsx): the title's picture out of focus, the cat, and in one line
/// how far the source has come.
struct LoaderView: View {
    let request: PlaybackRequest
    let swarm: Swarm?
    /// How many sources gave way to this one.
    let gaveWay: Int
    /// Its peers take long: another source is offered.
    let slow: Bool
    let kid: Bool
    /// When the film came: the page opens into it.
    var opens: CFTimeInterval?
    let cancel: () -> Void
    let retry: () -> Void

    var body: some View {
        let stuck = swarm?.phase == Swarm.Phase.none
        FilmStage(title: request.title, art: request.episode?.thumbnail ?? request.title.backdrop, line: episodeLine, alive: !stuck, share: swarm.map(\.readiness), opens: opens,
                  cancel: stuck ? nil : (slow && request.hasOthers ? tr("Choose another source") : tr("Cancel"), cancel)) {
            if stuck { nobody } else { LoafWords(says) }
        }
    }

    private var episodeLine: String? {
        guard let n = request.numbers else { return nil }
        return tr("S{s} E{e}", ["s": n.season, "e": n.episode]) + (request.episode.map { " · \($0.label)" } ?? "")
    }

    /// One line, always: that it is loafing, until there is something better to know.
    private var says: String {
        guard let swarm else { return request.isRemote && gaveWay > 0 ? tr("Trying source {n}", ["n": gaveWay + 1]) : LoafWords.loafing }
        if swarm.phase == .slow || slow {
            if !kid, SourceTrouble.isHeavy(bytes: request.source?.size ?? (swarm.length > 0 ? Double(swarm.length) : nil)) {
                return tr("Heads up: this is a large file for peer-to-peer streaming, so it can take a while to start. A 1080p source or a debrid service will load faster.")
            }
            if swarm.phase == .slow { return tr("Found peers but no data yet. The torrent may be slow.") }
            return tr("This source is slow. Try another.") + (swarm.peers > 0 ? " (\(swarm.peersText), \(swarm.speedText))" : "")
        }
        let share = Int((swarm.readiness * 100).rounded())
        return LoafWords.loafing + (share > 0 ? " \(share)%" : "")
    }

    private var nobody: some View {
        VStack(spacing: 10) {
            Text(tr("No peers found")).font(Typeface.heading)
            Text(tr("Couldn't connect to any peers for this torrent. It may be unreachable on your network (some ISPs and VPNs block torrent traffic)."))
                .font(Typeface.lead).foregroundStyle(.white.opacity(0.7)).frame(maxWidth: 440)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                FilmPill(tr("Go back"), prominent: false, action: cancel)
                FilmPill(tr("Try again"), prominent: true, action: retry)
            }
            .padding(.top, 8)
        }
    }
}

/// The one line under the cat.
struct LoafWords: View {
    /// The app's own word, in every language.
    static let loafing = "Loafing…"
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: 16, weight: .medium).monospacedDigit()).foregroundStyle(.white.opacity(0.85)).lineSpacing(3)
            .frame(maxWidth: 440).fixedSize(horizontal: false, vertical: true)
            .contentTransition(.opacity).animation(Motion.quick, value: text)
    }
}

/// What is on its way, small and in the corner where the player has it over its timeline: the episode, and under it the
/// film's own lettering, or its name.
private struct CornerTitle: View {
    let title: TitleRef
    let line: String?
    @State private var logo: CGImage?
    @State private var asked = false

    var body: some View {
        VStack(alignment: .leading, spacing: logo == nil ? 2 : 8) {
            if let line { Text(line).font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(1) }
            if let logo {
                let size = LogoCut.size(logo, area: 7_400, within: CGSize(width: 220, height: 58))
                Image(decorative: logo, scale: 1).resizable().interpolation(.high)
                    .renderingMode(LogoTone.isBlack(logo, at: title.logoArt ?? "") ? .template : .original)
                    .frame(width: size.width, height: size.height)
                    .accessibilityHidden(false).accessibilityLabel(title.name).transition(.opacity)
            } else {
                Text(title.name).font(.system(size: 24, weight: .bold)).lineLimit(1).opacity(asked ? 1 : 0)
            }
        }
        .task(id: title.id) {
            let art = title.logoArt, pixels = ImageCache.bucket(720)
            if let art, let here = ImageCache.shared.cached(art, pixels: pixels) { logo = LogoCut.cut(here, at: art); return }
            let found = if let art { await ImageCache.shared.image(art, pixels: pixels) } else { CGImage?.none }
            if !Task.isCancelled { withAnimation(Motion.quick) { logo = found.map { LogoCut.cut($0, at: art ?? "") }; asked = true } }
        }
    }
}

/// What stands on screen while a film is on its way, from the press of Play to its first frame: its picture out of
/// focus, the cat on the progress bar with a line under it, and the title in the corner. It is made of two halves that
/// meet at the bar, and opens there into the film.
struct FilmStage<Words: View>: View {
    let title: TitleRef
    let art: String?
    let line: String?
    /// Something is on its way: the cat and the bar move.
    let alive: Bool
    /// How far it is; nil where there is nothing to count.
    var share: Double?
    var opens: CFTimeInterval?
    let cancel: (label: String, press: () -> Void)?
    @ViewBuilder let words: Words
    @State private var coat: LoafCoat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Where things are in a window of this height; the smallest there is is 480 high.
    struct Places {
        /// From the window's edges, as in the player.
        static var margin: CGFloat { 28 }
        let seam, cat: CGFloat

        init(_ height: CGFloat) {
            seam = (height * 0.56).rounded()
            cat = min(max(height * 0.5, 220), 420).rounded()
        }
    }

    var body: some View {
        GeometryReader { g in
            let at = Places(g.size.height)
            VStack(spacing: 0) {
                // It lies over the lower half, whose edge the cat hangs over.
                LoafHalf(away: -(at.seam + g.size.height * 0.12), opens: opens) { upper(at, g.size) }.frame(height: at.seam).zIndex(1)
                LoafHalf(away: g.size.height * 1.02 - at.seam, opens: opens) { lower(at, g.size) }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {}
        .accessibilityElement(children: .contain)
        .task(id: art) {
            guard let art else { coat = nil; return }
            coat = FilmLight.coat(art)
            if coat == nil { coat = await FilmLight.read(art, pixels: FilmBackdrop.pixels) }
        }
    }

    private func upper(_ at: Places, _ size: CGSize) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            LoafCat(coat: coat ?? FilmLight.coat(art) ?? .silver, moves: alive && !reduceMotion, opens: opens)
                .frame(width: at.cat, height: at.cat / LoafCat.shape)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 40)
        // The cat's belly is on the bar, not on its middle.
        .padding(.bottom, 1)
        .frame(width: size.width, height: at.seam)
        // Behind the cat, whose chin hangs over it.
        .background(alignment: .bottom) { LoafEdge(bar: at.cat, opens: opens).frame(height: LoafOpening.thin) }
        .background { FilmBackdrop(art: art).frame(width: size.width, height: size.height).frame(height: at.seam, alignment: .top).clipped() }
        .overlay(alignment: .bottom) {
            LoadingBar(share: share, runs: alive).frame(width: at.cat, height: 3).offset(y: 1.5)
                .opacity(opens == nil ? 1 : 0).animation(.easeOut(duration: 0.15), value: opens == nil)
        }
        .foregroundStyle(.white)
    }

    private func lower(_ at: Places, _ size: CGSize) -> some View {
        VStack(spacing: 0) {
            words.multilineTextAlignment(.center).padding(.top, 22)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 40)
        .frame(width: size.width, height: size.height - at.seam)
        .overlay(alignment: .bottomLeading) {
            // Where nothing plays there are buttons in the middle, which need the room in a small window.
            if cancel != nil || size.height > 640 { CornerTitle(title: title, line: line).frame(maxWidth: size.width * 0.55, alignment: .leading).padding(Places.margin) }
        }
        .overlay(alignment: .bottomTrailing) {
            if let cancel {
                Button(action: cancel.press) {
                    Label(cancel.label, systemImage: "xmark").font(.system(size: 13, weight: .medium)).contentTransition(.opacity)
                        .padding(.horizontal, 22).frame(height: 40)
                        // Without it only the words are the button, and the page under it swallows the rest.
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .padding(Places.margin)
                .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: cancel?.label)
        .background { FilmBackdrop(art: art).frame(width: size.width, height: size.height).frame(height: size.height - at.seam, alignment: .bottom).clipped() }
        .overlay(alignment: .top) { LoafEdge(bar: at.cat, opens: opens).frame(height: LoafOpening.thin) }
        .foregroundStyle(.white)
    }
}

/// The title's picture out of focus, behind the loader and the error card.
struct FilmBackdrop: View {
    let art: String?
    fileprivate static let width: CGFloat = 960
    static var pixels: Int { ImageCache.bucket(width * 2) }

    init(art: String?) { self.art = art }
    init(request: PlaybackRequest) { art = request.episode?.thumbnail ?? request.title.backdrop }

    var body: some View {
        ZStack {
            Color.black
            RemoteImage(art, width: Self.width, height: 540)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .saturation(1.4)
                .blur(radius: 28)
                .opacity(0.4)
                .clipped()
            LinearGradient(colors: [.black.opacity(0.65), .black.opacity(0.55), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// The loader over the player, from before the first frame until it has opened into the film.
struct LoaderCover: View {
    let model: PlayerModel
    /// It is still opening, though the film runs.
    @Binding var opening: Bool
    @State private var opens: CFTimeInterval?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let failed = model.failure != nil || model.live?.dead == true, waits = model.awaitingFrame && !failed
        ZStack {
            if waits || (opening && !failed) {
                LoaderView(request: model.request, swarm: model.swarm, gaveWay: model.gaveWay, slow: model.slowPeers, kid: model.kid, opens: opens, cancel: { model.cancelToList() }, retry: { model.retry() })
                    .allowsHitTesting(waits)
                    .accessibilityHidden(!waits)
                    // Once it has opened there is nothing left of it to fade.
                    .transition(opens == nil ? .opacity : .asymmetric(insertion: .opacity, removal: .identity))
            }
        }
        .onChange(of: waits, initial: true) { _, waits in
            guard !waits else { opens = nil; opening = true; return }
            guard opening else { return }
            // Changing channels has to be quick, and with less movement nothing travels: there it only fades.
            if failed || reduceMotion || model.request.isLive { opening = false } else { opens = CACurrentMediaTime() }
        }
        .task(id: opens) {
            guard opens != nil, (try? await Task.sleep(for: .seconds(LoafOpening.length))) != nil else { return }
            opening = false
        }
        // Made small meanwhile: the film is simply there when it is large again.
        .onDisappear { opening = false }
    }
}

struct FilmPill: View {
    let label: String
    var symbol: String?
    let prominent: Bool
    let action: () -> Void

    init(_ label: String, symbol: String? = nil, prominent: Bool, action: @escaping () -> Void) {
        self.label = label; self.symbol = symbol; self.prominent = prominent; self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol) }
                Text(label)
            }
            .font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, 22).frame(height: 40)
            .foregroundStyle(prominent ? .black : Theme.ink)
            .background(prominent ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.fill), in: .capsule)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// The title's logo, or its name where it has none.
struct TitleArt: View {
    let title: TitleRef
    let height: CGFloat
    let font: Font
    @State private var logo: CGImage?
    @State private var asked = false

    var body: some View {
        ZStack {
            if let logo {
                Image(decorative: logo, scale: 1).resizable().aspectRatio(contentMode: .fit)
                    .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
                    .transition(.opacity)
            } else if asked {
                Text(title.name).font(font).multilineTextAlignment(.center).minimumScaleFactor(0.5).lineLimit(2)
                    .transition(.opacity)
            }
        }
        .frame(height: height)
        .task(id: title.id) {
            if let art = title.logoArt {
                if let here = ImageCache.shared.cached(art, pixels: 1024) { logo = here; return }
                let found = await ImageCache.shared.image(art, pixels: 1024)
                withAnimation(Motion.quick) { logo = found; asked = true }
            } else { asked = true }
        }
        .accessibilityLabel(title.name)
    }
}

/// Fills as the source comes; runs back and forth where there is nothing to count.
struct LoadingBar: View {
    /// Nil or 0: not known.
    let share: Double?
    var runs = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.14))
                if let share, share > 0.01 {
                    Capsule().fill(.white).frame(width: g.size.width * share)
                        .animation(.linear(duration: 1), value: share)
                        .transition(.opacity)
                } else {
                    RunningPart(on: runs && !reduceMotion).opacity(runs ? 1 : 0)
                        .transition(.opacity)
                }
            }
        }
        .clipShape(Capsule())
    }
}

/// Peers, speed and share over the film while the controls are up (p2p-status-chip.tsx).
struct SwarmChip: View {
    let swarm: Swarm

    private var connecting: Bool { !swarm.sawData && swarm.peers == 0 && swarm.speed == 0 }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: swarm.percent == 100 ? "checkmark" : connecting ? "ellipsis" : "point.3.connected.trianglepath.dotted")
                .font(.system(size: 11, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
            Text(text).font(Typeface.small.weight(.semibold).monospacedDigit())
        }
        .foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 12).frame(height: 28)
        .glassEffect(.regular, in: .capsule)
    }

    private var text: String {
        if swarm.percent == 100 { return tr("Fully downloaded") }
        if connecting { return swarm.searching ? tr("Finding peers") : tr("Connecting") }
        return ([swarm.peersText, swarm.speedText] + (swarm.percent.map { ["\($0)%"] } ?? [])).joined(separator: " · ")
    }
}

struct SourceErrorCard: View {
    let error: SourceError
    let retry: () -> Void
    /// Nil where there is no list to go back to.
    let choose: (() -> Void)?

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: error.status == 0 ? "wifi.slash" : "exclamationmark.triangle.fill")
                .font(.system(size: 30)).foregroundStyle(Theme.danger)
            VStack(spacing: 8) {
                Text(error.title).font(.system(size: 20, weight: .semibold))
                Text(error.detail).font(Typeface.body).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
            }
            if error.exhausted ? error.host != nil : error.status != nil {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(error.exhausted ? tr("Last source tried") : tr("Source said")).foregroundStyle(Theme.inkSubtle)
                        Spacer()
                        if !error.exhausted, let status = error.status { Text(status == 0 ? tr("No response") : SourceTrouble.answer(status)).foregroundStyle(Theme.ink).monospacedDigit() }
                    }
                    if let host = error.host { Text(host).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Theme.inkMuted).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
                }
                .font(Typeface.small.weight(.medium))
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Theme.fillWell, in: .rect(cornerRadius: 10))
            }
            HStack(spacing: 10) {
                FilmPill(tr("Retry"), symbol: "arrow.clockwise", prominent: choose == nil, action: retry)
                if let choose { FilmPill(tr("Choose another source"), symbol: "list.bullet", prominent: true, action: choose) }
            }
            .padding(.top, 4)
        }
        .padding(28)
        .frame(width: 440)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }
}
