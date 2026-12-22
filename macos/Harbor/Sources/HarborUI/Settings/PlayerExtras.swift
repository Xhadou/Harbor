import HarborKit
import SwiftUI

// What the player shows because the profile's settings ask for it: its title, the badges, and the questions.

/// The title at the top of the player, in the order and size picked in Settings › Appearance.
struct PlayerTitle: View {
    let model: PlayerModel
    let app: AppModel

    var body: some View {
        let lines = lines, scale = app.scale("playerTitleScale")
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(lines.0).font(.system(size: 17 * scale, weight: .semibold))
                if let under = lines.1 { Text(under).font(.system(size: 13 * scale)).foregroundStyle(.white.opacity(0.7)) }
            }
            QualityBadges(labels: model.badges, bar: app.setting("qualityBadgeStyle") != "chips")
        }
    }

    private var lines: (String, String?) {
        let r = model.request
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

/// The picture and sound as they really are (quality-badge.tsx).
struct QualityBadges: View {
    let labels: [String]
    let bar: Bool
    private static let gold = Color(hex: 0xFCD34D)

    private func isHDR(_ l: String) -> Bool { ["HDR", "HDR10+", "DV"].contains(l) }

    var body: some View {
        Group {
            if labels.isEmpty {
                EmptyView()
            } else if bar {
                HStack(spacing: 10) {
                    Capsule().fill(Theme.accent).frame(width: 2.5)
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(labels, id: \.self) { l in
                            Text(l).font(.system(size: 12, weight: .semibold)).tracking(0.8)
                                .foregroundStyle(isHDR(l) ? Self.gold : .white.opacity(0.9))
                        }
                    }
                }
                .fixedSize()
            } else {
                HStack(spacing: 6) {
                    ForEach(labels, id: \.self) { l in
                        Text(l).font(.system(size: 10.5, weight: .bold)).tracking(0.6)
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .foregroundStyle(isHDR(l) ? Self.gold : .white.opacity(0.9))
                            .background((isHDR(l) ? Self.gold : .white).opacity(0.12), in: .rect(cornerRadius: 6))
                    }
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .transition(.opacity)
        .animation(Motion.quick, value: labels)
    }
}

/// A question over the picture: carry on or start over, still there, or leave.
struct PlayerPromptView: View {
    let model: PlayerModel
    let app: AppModel
    let prompt: PlayerPrompt
    @State private var dontAsk = false
    @State private var second = false
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).contentShape(Rectangle()).onTapGesture { if prompt == .leave { model.answer(false) } }
            VStack(spacing: 10) {
                Text(heading).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
                Text(words).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                if prompt == .leave {
                    Toggle(tr("Don't ask me again"), isOn: $dontAsk).toggleStyle(.checkbox).font(Typeface.body).foregroundStyle(Theme.inkMuted).padding(.top, 8)
                }
                HStack(spacing: 12) {
                    TimelineView(.periodic(from: .now, by: 1)) { t in
                        Button(other(t.date)) { model.answer(false) }.buttonStyle(PromptButton(primary: false, lit: second))
                    }
                    Button(first) { model.answer(true, dontAsk: dontAsk) }.buttonStyle(PromptButton(primary: true, lit: !second))
                }
                .padding(.top, 16)
            }
            .multilineTextAlignment(.center)
            .padding(28)
            .frame(width: 420)
            .glassEffect(.regular.tint(.black.opacity(0.4)), in: .rect(cornerRadius: 24))
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onSideKeys { second = $0 < 0; return .handled }
        .onKeyPress(.return) { model.answer(!second, dontAsk: dontAsk); return .handled }
        .onKeyPress(.space) { model.answer(!second, dontAsk: dontAsk); return .handled }
        .onKeyPress(.escape) {
            // Escape is the way out of the player here, but only back to the picture from its own question.
            if case .leave = prompt { model.answer(false) } else { model.close() }
            return .handled
        }
    }

    private var heading: String {
        switch prompt {
        case .resume: tr("Pick up where you left off")
        case .stillWatching: tr("Still watching?")
        case .leave: tr("Leave the show?")
        }
    }

    private var words: String {
        let r = model.request
        switch prompt {
        case .resume: return r.title.name
        case .stillWatching: return r.title.name + (model.nextVideo.map { " · " + tr("S{s} E{e}", ["s": $0.season, "e": $0.episode]) + " · \($0.label)" } ?? "")
        case .leave: return tr("We'll save your spot so you can pick up right where you left off.")
        }
    }

    private var first: String {
        switch prompt {
        case .resume(let ms): tr("Resume from {time}", ["time": clock(Double(ms) / 1000)])
        case .stillWatching: tr("Keep watching")
        case .leave: tr("Leave")
        }
    }

    private func other(_ now: Date) -> String {
        switch prompt {
        case .resume: tr("Start Over")
        case .stillWatching(let until): tr("Stop ({n})", ["n": max(0, Int(until.timeIntervalSince(now).rounded(.up)))])
        case .leave: tr("Keep watching")
        }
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
            .lift(lit, width: 180)
    }
}

extension KeyPress {
    /// The press as the web names it, as `NSEvent.webKey`.
    var webName: String {
        let named: [KeyEquivalent: String] = [
            .escape: "Escape", .return: "Enter", .delete: "Backspace", .deleteForward: "Delete", .tab: "Tab", .space: " ", .leftArrow: "ArrowLeft",
            .rightArrow: "ArrowRight", .downArrow: "ArrowDown", .upArrow: "ArrowUp", .home: "Home", .end: "End", .pageUp: "PageUp", .pageDown: "PageDown",
        ]
        return Hotkeys.name(named[key] ?? String(key.character), control: modifiers.contains(.control), shift: modifiers.contains(.shift),
                            option: modifiers.contains(.option), command: modifiers.contains(.command))
    }
}

func clock(_ seconds: Double) -> String {
    let s = Int(max(seconds, 0))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}
