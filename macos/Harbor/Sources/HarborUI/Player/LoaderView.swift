import HarborEngine
import HarborKit
import SwiftUI

/// How a torrent is doing, as the loader and the chip over the film show it.
struct Swarm: Equatable {
    enum Phase { case searching, connected, slow, none }

    var peers = 0
    var speed: Int64 = 0
    var downloaded: Int64 = 0
    var length: Int64 = 0
    var searching = true
    var sawData = false
    var phase = Phase.searching

    /// Percent of the film here.
    var percent: Int? { length > 0 ? Int(min(100, (Double(downloaded) / Double(length) * 100).rounded())) : nil }

    /// How near it is to starting, 0 to 1 (readinessScore).
    var readiness: Double {
        let enough = min(8_388_608, max(2_097_152, Double(length) * 0.008))
        return min(0.99, min(1, Double(peers) / 8) * 0.2 + min(1, Double(downloaded) / enough) * 0.7 + min(1, Double(speed) / 1_048_576) * 0.1)
    }

    mutating func take(_ s: TorrentEngine.Stats, waited: TimeInterval) {
        peers = s.unchoked > 0 ? s.unchoked : s.peers
        speed = s.downloadSpeed
        downloaded = max(s.streamProgress, s.finished ? s.streamLen : 0)
        length = s.streamLen
        searching = s.peerSearchRunning
        sawData = sawData || peers > 0 || downloaded > 0 || speed > 0
        if downloaded > 0 || speed > 0 { phase = .connected }
        else if peers == 0 { phase = !sawData && waited > 75 ? .none : .searching }
        else { phase = waited > 90 ? .slow : .connected }
    }

    var speedText: String {
        if speed >= 1_048_576 { return String(format: "%.1f MB/s", Double(speed) / 1_048_576) }
        return "\(speed / 1024) KB/s"
    }

    var peersText: String { "\(peers) \(peers == 1 ? tr("peer") : tr("peers"))" }
}

/// Before the first frame (cinematic-player-loader.tsx): the title's picture out of focus, its logo,
/// the episode, and how far the source has come.
struct LoaderView: View {
    let request: PlaybackRequest
    let swarm: Swarm?
    let buffering: Bool
    /// How many sources gave way to this one.
    let gaveWay: Int
    /// Its peers take long: another source is offered.
    let slow: Bool
    let kid: Bool
    let cancel: () -> Void
    let retry: () -> Void

    var body: some View {
        let stuck = swarm?.phase == Swarm.Phase.none
        FilmStage(title: request.title, art: request.episode?.thumbnail ?? request.title.backdrop, line: episodeLine, alive: !stuck, cancel: stuck ? nil : (slow && request.hasOthers ? tr("Choose another source") : tr("Cancel"), cancel)) {
            if stuck { nobody } else { progress }
        }
    }

    private var episodeLine: String? {
        guard let n = request.numbers else { return nil }
        return tr("S{s} E{e}", ["s": n.season, "e": n.episode]) + (request.episode.map { " · \($0.label)" } ?? "")
    }

    private var progress: some View {
        VStack(spacing: 14) {
            LoadingBar(share: swarm.map(\.readiness)).frame(width: 300, height: 5)
            Text(swarm != nil ? (buffering ? tr("Buffering") : tr("Preparing stream")) : !request.isRemote ? tr("Loading") : gaveWay > 0 ? tr("Trying source {n}", ["n": gaveWay + 1]) : tr("Connecting"))
                .font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.7))
            if let swarm {
                Text(swarm.peers > 0 ? "\(swarm.peersText) · \(swarm.speedText)" : tr("Looking for peers…"))
                    .font(Typeface.body.monospacedDigit()).foregroundStyle(.white.opacity(0.55))
                if slow, swarm.phase != .slow {
                    Text(tr("This source is slow. Try another.")).font(Typeface.small).foregroundStyle(.white.opacity(0.55)).transition(.opacity)
                }
                if swarm.phase == .slow {
                    Text(tr("Found peers but no data yet. The torrent may be slow."))
                        .font(Typeface.small).foregroundStyle(.white.opacity(0.55))
                }
                if !kid, SourceTrouble.isHeavy(bytes: request.source?.size ?? (swarm.length > 0 ? Double(swarm.length) : nil)) {
                    Text(tr("Heads up: this is a large file for peer-to-peer streaming, so it can take a while to start. A 1080p source or a debrid service will load faster."))
                        .font(Typeface.small).foregroundStyle(Color(hex: 0xFCD34D).opacity(0.85)).multilineTextAlignment(.center).lineSpacing(2)
                        .frame(maxWidth: 440).fixedSize(horizontal: false, vertical: true).padding(.top, 4).transition(.opacity)
                }
            }
        }
    }

    private var nobody: some View {
        VStack(spacing: 14) {
            Text(tr("No peers found")).font(Typeface.heading)
            Text(tr("Couldn't connect to any peers for this torrent. It may be unreachable on your network (some ISPs and VPNs block torrent traffic)."))
                .font(Typeface.lead).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center).frame(maxWidth: 440)
            HStack(spacing: 10) {
                FilmPill(tr("Go back"), prominent: false, action: cancel)
                FilmPill(tr("Try again"), prominent: true, action: retry)
            }
            .padding(.top, 8)
        }
    }
}

/// What stands on screen while a film is on its way, from the press of Play to its first frame: its picture out
/// of focus, its logo breathing, the episode, and under them what is going on.
struct FilmStage<Words: View>: View {
    let title: TitleRef
    let art: String?
    let line: String?
    let alive: Bool
    let cancel: (label: String, press: () -> Void)?
    @ViewBuilder let words: Words
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            FilmBackdrop(art: art)
            VStack(spacing: 28) {
                TitleArt(title: title, height: 150, font: .system(size: 56, weight: .bold))
                    .frame(maxWidth: 640, maxHeight: 176)
                    .modifier(Pulse(on: !reduceMotion && alive))
                if let line { Text(line).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center) }
                words
            }
            .padding(.horizontal, 40)
            if let cancel {
                Button(action: cancel.press) {
                    Label(cancel.label, systemImage: "xmark").font(.system(size: 13, weight: .medium)).contentTransition(.opacity)
                        .padding(.horizontal, 22).frame(height: 40)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 40)
                .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .contentShape(Rectangle())
        .onTapGesture {}
        .accessibilityElement(children: .contain)
    }
}

/// The title's picture out of focus, behind the loader and the error card.
struct FilmBackdrop: View {
    let art: String?

    init(art: String?) { self.art = art }
    init(request: PlaybackRequest) { art = request.episode?.thumbnail ?? request.title.backdrop }

    var body: some View {
        ZStack {
            Color.black
            RemoteImage(art, width: 960, height: 540)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .saturation(1.4)
                .blur(radius: 28)
                .opacity(0.4)
                .clipped()
            LinearGradient(colors: [.black.opacity(0.65), .black.opacity(0.55), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
        }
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

/// A breath in and out while something is on its way.
private struct Pulse: ViewModifier {
    let on: Bool
    @State private var low = false

    func body(content: Content) -> some View {
        content.opacity(on && low ? 0.55 : 1)
            .onAppear {
                guard on else { return }
                withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { low = true }
            }
    }
}

/// Fills as the source comes; runs back and forth where there is nothing to count.
struct LoadingBar: View {
    /// Nil or 0: not known.
    let share: Double?
    @State private var there = false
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
                    Capsule().fill(.white.opacity(0.75)).frame(width: g.size.width * 0.3)
                        .offset(x: there ? g.size.width * 0.7 : 0)
                        .onAppear {
                            guard !reduceMotion else { return }
                            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { there = true }
                        }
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

/// Why a source did not play, and what to do about it (source-error-card.tsx).
struct SourceError: Equatable {
    /// What the server answered; 0 when it didn't.
    var status: Int?
    var host: String?
    var title: String
    var detail: String
    /// Harbor went through all it had.
    var exhausted = false
    /// Nothing came so far; it still may.
    var silent = false
    /// What the player itself said of a file.
    var said: String?
    /// Its debrid services are down, not the source.
    var down = false

    /// A clip came in place of the film, and there is no other source to try.
    init(placeholder: Bool) {
        title = tr("Harbor couldn't play this source")
        detail = tr("Last source wasn't actually cached on your debrid yet. Pick another from the list.")
    }

    init(status: Int?, host: String?, exhausted: Bool = false) {
        self.status = status; self.host = host; self.exhausted = exhausted
        if exhausted {
            title = tr("Harbor couldn't start any source")
            detail = tr("Every source Harbor tried failed to start. Pick a different one, or try again in a moment.")
        } else if status == 0 {
            title = tr("This source didn't respond")
            detail = tr("The provider's server could not be reached. It may be offline, or you have no connection.")
        } else if let status, status >= 500 {
            title = tr("This source is down")
            detail = tr("The provider's server returned an error. Nothing on Harbor's side can fix this. Pick another source.")
        } else if let status, status >= 400 {
            title = tr("This source rejected the stream")
            detail = tr("The provider refused the request. The link is likely expired, region locked, or out of quota.")
        } else {
            title = tr("Harbor couldn't play this source")
            detail = tr("The source responded but the stream would not open. Try a different one.")
        }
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
