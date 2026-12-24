import HarborKit
import SwiftUI
import WebKit

/// Clips of somebody or of a tournament (athlete-videos.tsx): they play in the app, over the page.
struct ClipGrid: View {
    let model: AppModel
    let clips: [AthleteClip]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 16, alignment: .top)], alignment: .leading, spacing: 20) {
            ForEach(clips) { c in ClipCard(model: model, clip: c) }
        }
    }
}

private struct ClipCard: View {
    let model: AppModel
    let clip: AthleteClip
    @State private var over = false
    @State private var place = PlaceBook()

    final class PlaceBook { var frame: CGRect = .zero }

    var body: some View {
        let go = { model.watch(clip, from: place.frame) }
        Button(action: go) {
            VStack(alignment: .leading, spacing: 8) {
                Theme.elevated.aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { GeometryReader { g in if let i = clip.image { CardPicture(i, width: g.size.width, height: g.size.height) } else { Theme.elevated } } }
                    .overlay { Image(systemName: "play.fill").font(.system(size: 16)).foregroundStyle(.white).frame(width: 40, height: 40).background(.black.opacity(0.5), in: .circle) }
                    .overlay(alignment: .bottomTrailing) { if let d = clip.duration, !d.isEmpty { Text(verbatim: d).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white).padding(.horizontal, 6).frame(height: 20).background(.black.opacity(0.7), in: .rect(cornerRadius: 5)).padding(8) } }
                    .clipShape(.rect(cornerRadius: Theme.cardRadius))
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { [place] in place.frame = $0 }
                Text(verbatim: clip.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                Text(verbatim: clip.publisher ?? "ESPN").font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }
        .scaleEffect(over ? 1.02 : 1).animation(over ? Motion.liftIn : Motion.liftOut, value: over)
        .spot("clip:\(clip.id)", radius: 16, press: go)
    }
}

extension AppModel {
    /// Over the page, as a trailer is: from YouTube as a file, from ESPN in its own player.
    func watch(_ c: AthleteClip, from rect: CGRect?) {
        var clip = TrailerRequest(title: TitleRef(id: "clip:\(c.id)", type: "clip", name: c.title, poster: nil, background: c.image), ids: c.tube.map { [$0] } ?? [], origin: rect)
        clip.address = c.url
        if c.tube == nil { clip.page = "https://www.espn.com/core/video/iframe?id=\(c.id)&endcard=false" }
        showTrailer(clip)
    }
}

/// A publisher's own player. It keeps nothing, and its links open in the browser.
struct ClipPage: NSViewRepresentable {
    let address: String

    func makeNSView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        c.mediaTypesRequiringUserActionForPlayback = []
        c.preferences.isElementFullscreenEnabled = false
        let v = WKWebView(frame: .zero, configuration: c)
        v.underPageBackgroundColor = .black
        v.navigationDelegate = context.coordinator
        v.uiDelegate = context.coordinator
        if let u = URL(string: address), HarborEnvironment.current["HARBOR_DEV_ISOLATED"] == nil { v.load(URLRequest(url: u)) }
        return v
    }
    func updateNSView(_ v: WKWebView, context: Context) {}
    func makeCoordinator() -> Guide { Guide() }
    static func dismantleNSView(_ v: WKWebView, coordinator: Guide) { v.stopLoading(); v.loadHTMLString("", baseURL: nil) }

    final class Guide: NSObject, WKNavigationDelegate, WKUIDelegate {
        func webView(_ v: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard a.navigationType == .linkActivated, let u = a.request.url else { return .allow }
            if u.scheme == "https" { NSWorkspace.shared.open(u) }
            return .cancel
        }
        func webView(_ v: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let u = a.request.url, u.scheme == "https" { NSWorkspace.shared.open(u) }
            return nil
        }
    }
}
