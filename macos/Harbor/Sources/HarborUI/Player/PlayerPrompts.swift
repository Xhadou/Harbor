import HarborKit
import SwiftUI

// What the player shows because the profile's settings ask for it: its title, the badges, and the questions.

/// The title over the timeline, in the order and size picked in Settings › Appearance: which episode, and under that the
/// film's own lettering, or its name.
struct PlayerTitle: View {
    let model: PlayerModel
    let app: AppModel
    @State private var logo: CGImage?

    private var logoURL: String? { app.flag("playerTitleLogo") && model.live == nil ? model.request.title.logoArt ?? model.request.meta?.logo : nil }

    var body: some View {
        let lines = model.tools.editing && model.tools.scene == .live ? (tr("Live TV"), tr("Live now")) : lines, scale = app.scale("playerTitleScale"), over = logo == nil ? lines.1 : beside
        Button { model.openAbout() } label: {
            VStack(alignment: .leading, spacing: logo == nil ? 2 : 8) {
                if let over { Text(over).font(.system(size: 14 * scale, weight: .medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(1) }
                if let logo {
                    let size = LogoCut.size(logo, area: 7_400 * scale * scale, within: CGSize(width: 220 * scale, height: 58 * scale))
                    Image(decorative: logo, scale: 1).resizable().interpolation(.high)
                        .renderingMode(LogoTone.isBlack(logo, at: logoURL ?? "") ? .template : .original).foregroundStyle(.white)
                        .frame(width: size.width, height: size.height)
                        .accessibilityHidden(false).accessibilityLabel(model.request.title.name).transition(.opacity)
                } else {
                    Text(lines.0).font(.system(size: 24 * scale, weight: .bold)).lineLimit(1).transition(.opacity)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(model.hasAbout && !model.tools.editing)
        .help(model.hasAbout ? tr("About this title") : "")
        .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
        .task(id: logoURL) {
            let found = if let logoURL { await ImageCache.shared.image(logoURL, pixels: ImageCache.bucket(720)) } else { CGImage?.none }
            let cut = found.map { i in LogoCut.cut(i, at: logoURL ?? "") }
            if !Task.isCancelled { withAnimation(Motion.quick) { logo = cut } }
        }
    }

    /// What stands over the artwork, which already says the name: "S3 E2 · It's All Good".
    private var beside: String? {
        let r = model.request
        guard model.live == nil, let n = r.numbers else { return lines.1 }
        return ([tr("S{s} E{e}", ["s": n.season, "e": n.episode]), r.episode?.label].compactMap(\.self) + (r.home.map { [$0.line].compactMap(\.self) } ?? [])).joined(separator: " · ")
    }

    private var lines: (String, String?) {
        let r = model.request
        if let live = model.live { return live.words }
        // The release's own words stand in where the picture has no badge.
        let quality = r.home?.line ?? (app.flag("showQualityInfo") && model.badges.isEmpty ? r.sourceLabel : nil)
        guard let se = seasonEpisode(r.title.id, r.title.isMovie ? nil : r.videoId) else { return (r.title.name, quality) }
        let place = tr("S{s} E{e}", ["s": se.season, "e": se.episode])
        let name = r.meta?.videos.first { $0.id == r.videoId }?.label
        let source = quality.map { " · \($0)" } ?? ""
        guard let name, !app.flag("playerTitleSeriesFirst") else { return (r.title.name, place + (name.map { " · \($0)" } ?? "") + source) }
        return (name, "\(r.title.name) · \(place)\(source)")
    }
}

/// A question over the picture: carry on or start over, still there, or leave.
struct PlayerPromptView: View {
    let model: PlayerModel
    let prompt: PlayerPrompt
    @State private var second = false
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).contentShape(Rectangle()).onTapGesture {}
            VStack(spacing: 10) {
                Text(heading).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
                Text(words).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                if case .resume(let ms) = prompt, let at = model.resumeMs(ms), let of = model.lengthMs(from: at) { SeenSoFar(at: at, of: of).transition(.opacity) }
                HStack(spacing: 12) {
                    TimelineView(.periodic(from: .now, by: 1)) { t in
                        Button(other(t.date)) { model.answer(false) }.buttonStyle(PromptButton(primary: false, lit: second))
                    }
                    Button(first) { model.answer(true) }.buttonStyle(PromptButton(primary: true, lit: !second))
                }
                .padding(.top, 16)
            }
            .multilineTextAlignment(.center)
            .padding(28)
            .frame(width: 420)
            .glassEffect(.regular.tint(.black.opacity(0.4)), in: .rect(cornerRadius: 24))
            .animation(Motion.quick, value: model.current && model.state.durationMs != nil)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onSideKeys { second = $0 < 0; return .handled }
        .onKeyPress(.return) { model.answer(!second); return .handled }
        .onKeyPress(.space) { model.answer(!second); return .handled }
        .onKeyPress(.escape) { model.close(); return .handled }
    }

    private var heading: String {
        switch prompt {
        case .resume: tr("Pick up where you left off")
        case .stillWatching: tr("Still watching?")
        case .mobile: tr("Your mobile data limit is reached")
        }
    }

    private var words: String {
        let r = model.request
        switch prompt {
        case .resume, .mobile: return r.title.name
        case .stillWatching: return r.title.name + (model.upcoming?.video.map { " · " + tr("S{s} E{e}", ["s": $0.season, "e": $0.episode]) + " · \($0.label)" } ?? "")
        }
    }

    private var first: String {
        switch prompt {
        case .resume(let ms): model.resumeWords(ms)
        case .stillWatching: tr("Keep watching")
        case .mobile: tr("Play anyway")
        }
    }

    private func other(_ now: Date) -> String {
        switch prompt {
        case .resume: tr("Start Over")
        case .stillWatching(let until): tr("Stop ({n})", ["n": max(0, Int(until.timeIntervalSince(now).rounded(.up)))])
        case .mobile: tr("common.cancel")
        }
    }
}

extension PlayerModel {
    /// The whole of what was left at `ms`: the film says so once it is open, and till then where it was kept.
    fileprivate func lengthMs(from ms: Int) -> Int? {
        let kept = appModel?.home.continueWatching.first { $0.title.id == request.title.id && $0.videoId == request.videoId }?.durationMs
        return ((current ? state.durationMs : nil) ?? kept).flatMap { $0 > ms ? $0 : nil }
    }
}

/// How far it was watched, as a bar and in words.
private struct SeenSoFar: View {
    let at: Int
    let of: Int

    var body: some View {
        let share = min(1, Double(at) / Double(of))
        VStack(spacing: 8) {
            Capsule().fill(.white.opacity(0.18)).frame(height: 4)
                .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(.white).frame(width: max(4, g.size.width * share)) } }
                .accessibilityHidden(true)
            Text(tr("{watched} of {total} watched ({pct}%).", ["watched": clockText(Double(at) / 1000), "total": clockText(Double(of) / 1000), "pct": Int((share * 100).rounded())]))
                .font(Typeface.small.monospacedDigit()).foregroundStyle(Theme.inkMuted)
        }
        .padding(.top, 8)
    }
}

private struct PromptButton: ButtonStyle {
    let primary: Bool
    let lit: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 40)
            .foregroundStyle(primary ? .black : Theme.ink)
            .background(primary ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.fill), in: .capsule)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .buttonLift(lit)
    }
}
