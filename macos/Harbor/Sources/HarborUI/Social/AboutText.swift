import AppKit
import HarborKit
import HarborPlayer
import SwiftUI
import WebKit

/// What somebody wrote about themselves, with its pictures and films in their place (about-card.tsx, bbcode.ts).
struct AboutText: View {
    let model: AppModel
    let words: MarkedText
    /// The page is on top. What plays stops when it isn't.
    var active = true
    /// The editor's preview: nothing in it can be pressed.
    var still = false
    @State private var room: CGFloat = 0
    @State private var playing: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(words.blocks.enumerated()), id: \.offset) { i, b in
                switch b {
                case .words(let runs):
                    Text(MarkedText.shown(runs)).font(.system(size: 14.5)).foregroundStyle(Theme.ink.opacity(0.9)).lineSpacing(4).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.openURL, OpenURLAction { url in go(url.absoluteString); return .handled })
                case .embed(let e, let link): if room > 0 { embed(e, link, i) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
        .onChange(of: words) { playing = nil }
        .onChange(of: active) { _, on in if !on { playing = nil } }
    }

    private func go(_ address: String) { if !still { model.leave(to: address) } }

    @ViewBuilder private func embed(_ e: AboutEmbed, _ link: String?, _ i: Int) -> some View {
        switch e {
        case .picture(let url): AboutPicture(url: url, room: room, press: link.map { l in { go(l) } })
        case .youtube, .video:
            AboutFilm(model: model, what: e, playing: playing == i, still: still, leave: go) { on in playing = on ? i : playing == i ? nil : playing }
                .frame(width: room, height: (room * 9 / 16).rounded())
        case .spotify(let type, let id): SpotifyPart(model: model, address: "https://open.spotify.com/embed/\(type)/\(id)").frame(maxWidth: 640).frame(height: 152)
        case .title(_, let kind, let name, let poster): card(kind, name, poster)
        }
    }

    private func card(_ kind: String, _ name: String, _ poster: String?) -> some View {
        HStack(spacing: 12) {
            CardPicture(poster, width: 44, height: 66).frame(width: 44, height: 66).background(Theme.raised)
                .overlay { if poster == nil { NoPicture(lit: false) } }.clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 3) {
                Text(tr(AboutEmbed.kindLabel(kind))).font(Typeface.caption).foregroundStyle(Theme.inkSubtle)
                Text(name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(10).frame(maxWidth: 340)
        .background(Theme.fillWell, in: .rect(cornerRadius: Theme.cardRadius))
        .accessibilityElement(children: .combine)
    }
}

/// As large as it is, or as wide as the page has room; nothing where it can't be had.
private struct AboutPicture: View {
    let url: String
    let room: CGFloat
    let press: (() -> Void)?
    @State private var image: CGImage?
    @Environment(\.artLive) private var live

    var body: some View {
        // Not a Group: one with nothing in it yet never asks for the picture.
        ZStack {
            if let image {
                let w = min(room, CGFloat(image.width)), shown = Image(decorative: image, scale: 1).resizable()
                    .frame(width: w, height: w * CGFloat(image.height) / CGFloat(max(image.width, 1))).clipShape(.rect(cornerRadius: Theme.cardRadius))
                Group { if let press { Button(action: press) { shown }.buttonStyle(.plain) } else { shown } }.transition(.opacity)
            }
        }
        .task(id: live) {
            guard live else { return }
            let found = await ImageCache.shared.image(url, pixels: ImageCache.bucket(room * 2))
            if !Task.isCancelled { withAnimation(Motion.quick) { image = found } }
        }
    }
}

/// A film in the page: its picture, and once pressed the film itself with a few controls.
private struct AboutFilm: View {
    let model: AppModel
    let what: AboutEmbed
    let playing: Bool
    let still: Bool
    let leave: (String) -> Void
    let turn: (Bool) -> Void
    @State private var reel = TrailerReel(goesOn: true)
    @State private var failed = false
    @State private var over = false
    @State private var lit = false

    private var id: String? { if case .youtube(let id) = what { id } else { nil } }
    private var file: String? { if case .video(let url) = what { url } else { nil } }

    var body: some View {
        // The picture is taller than its place; the place stays what it is.
        Color.black.overlay { screen }
            .environment(\.layoutDirection, .leftToRight)
            .clipShape(.rect(cornerRadius: Theme.cardRadius, style: .continuous))
            .contentShape(Rectangle())
            .onHover { over = $0 }
            .animation(Motion.quick, value: lit)
            .animation(Motion.quick, value: over)
            .animation(Motion.quick, value: failed)
            .animation(.easeInOut(duration: 0.35), value: reel.ready)
            .task(id: playing) { if playing { await start() } else { reel.close() } }
            .onDisappear { reel.close() }
    }

    private var screen: some View {
        ZStack {
            if let id { Color.clear.overlay { RemoteImage("https://i.ytimg.com/vi/\(id)/hqdefault.jpg", width: 640, height: 360) }.clipped().opacity(playing && reel.ready ? 0 : 1) }
            if playing {
                if let player = reel.player {
                    PlayerVideoView(player: player).opacity(reel.ready ? 1 : 0).contentShape(Rectangle()).onTapGesture(perform: toggle)
                }
                if !reel.ready, !failed { ProgressView().controlSize(.large).tint(.white).transition(.opacity) }
                if reel.ready, let s = reel.state { bars(s).opacity(over || s.paused || reel.ended ? 1 : 0) }
                shut.opacity(over || !reel.ready || reel.ended || reel.state?.paused == true ? 1 : 0)
            } else if !failed {
                Button { turn(true) } label: {
                    ZStack {
                        Color.black.opacity(lit ? 0.05 : 0.2)
                        Image(systemName: "play.fill").font(.system(size: 34, weight: .semibold)).foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 10).scaleEffect(lit ? 1.12 : 1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(still).onHover { lit = $0 && !still }
                .accessibilityLabel(tr("Play video"))
            }
            if failed { sorry.transition(.opacity) }
        }
    }

    private func start() async {
        failed = false
        let feed: TrailerFeed? = if let id { await model.extras.trailers.feed([id]) } else { file.map { TrailerFeed(url: $0) } }
        guard !Task.isCancelled else { return }
        guard let feed else { return fail() }
        reel.play(feed, start: 0, loop: false, muted: false, fill: false)
        while !Task.isCancelled, !reel.ready {
            if reel.state?.error != nil { return fail() }
            try? await Task.sleep(for: .milliseconds(300))
        }
    }

    private func fail() { failed = true; turn(false) }

    private func toggle() { if reel.ended { reel.again() } else { reel.player?.togglePause() } }

    private var shut: some View {
        Button { turn(false) } label: { Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)) }
            .buttonStyle(BarButton()).foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 6)
            .help(tr("Close")).accessibilityLabel(tr("Close"))
            .padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }

    private var sorry: some View {
        VStack(spacing: 14) {
            Text(tr("This video can't be played here.")).font(.system(size: 14)).foregroundStyle(.white)
            if let url = id.map({ "https://www.youtube.com/watch?v=\($0)" }) ?? file {
                Button(id == nil ? tr("Open in browser") : tr("Watch on YouTube")) { leave(url) }.buttonStyle(PillButton(large: true))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.65))
    }

    private func bars(_ s: PlayerState) -> some View {
        HStack(spacing: 10) {
            Button(action: toggle) {
                Image(systemName: reel.ended ? "arrow.counterclockwise" : s.paused ? "play.fill" : "pause.fill").font(.system(size: 16, weight: .semibold)).contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(BarButton()).help(reel.ended ? tr("Replay") : s.paused ? tr("Play") : tr("Pause"))
            TrailerLine(state: s) { to in if reel.ended { reel.again() }; reel.player?.seek(to: to) }
            Button { reel.player?.setMuted(!s.muted) } label: { Image(systemName: VolumeControl.icon(s)).font(.system(size: 14, weight: .medium)).contentTransition(.symbolEffect(.replace)) }
                .buttonStyle(BarButton()).help(s.muted ? tr("Unmute") : tr("Mute"))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12).padding(.bottom, 6).padding(.top, 30)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
}

// MARK: Spotify

/// Spotify's own small player. It is a web page, so it is made only once it is in view and the page has settled.
private struct SpotifyPart: View {
    let model: AppModel
    let address: String
    @State private var seen = false
    @State private var there = false
    @State private var ready = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.fillWell)
            if there, let url = URL(string: address), model.environment["HARBOR_DEV_ISOLATED"] == nil {
                SpotifyPage(url: url, leave: { model.leave(to: $0) }) { withAnimation(Motion.quick) { ready = true } }.opacity(ready ? 1 : 0)
            }
            if !ready { Label("Spotify", systemImage: "music.note").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.inkSubtle).transition(.opacity) }
        }
        .clipShape(.rect(cornerRadius: Theme.cardRadius))
        .onScrollVisibilityChange(threshold: 0.1) { seen = $0 }
        .task(id: seen) {
            guard seen, !there else { return }
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { there = true }
        }
    }
}

private struct SpotifyPage: NSViewRepresentable {
    let url: URL
    let leave: (String) -> Void
    let arrived: () -> Void

    func makeCoordinator() -> Guard { Guard(self) }

    func makeNSView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        let v = Passing(frame: .zero, configuration: c)
        v.navigationDelegate = context.coordinator
        v.uiDelegate = context.coordinator
        v.underPageBackgroundColor = .clear
        v.load(URLRequest(url: url))
        return v
    }

    func updateNSView(_ v: WKWebView, context: Context) { context.coordinator.parent = self }
    static func dismantleNSView(_ v: WKWebView, coordinator: Guard) { v.stopLoading() }

    /// The page goes on scrolling under the pointer here.
    private final class Passing: WKWebView {
        override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
    }

    final class Guard: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: SpotifyPage
        init(_ parent: SpotifyPage) { self.parent = parent }

        func webView(_ v: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            // Its own page and its parts; what is pressed in it is asked about like any other link.
            guard action.targetFrame?.isMainFrame ?? true, let to = action.request.url, to != parent.url else { return .allow }
            if action.navigationType == .linkActivated { parent.leave(to.absoluteString) }
            return action.navigationType == .linkActivated ? .cancel : to.host() == parent.url.host() ? .allow : .cancel
        }
        func webView(_ v: WKWebView, createWebViewWith c: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let to = action.request.url { parent.leave(to.absoluteString) }
            return nil
        }
        func webView(_ v: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin, initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision { .deny }
        func webView(_ v: WKWebView, didFinish navigation: WKNavigation!) { parent.arrived() }
    }
}
