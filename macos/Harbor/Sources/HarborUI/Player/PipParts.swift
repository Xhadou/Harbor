import AppKit
import HarborKit
import HarborPlayer
import SwiftUI

// What the small window has besides Play and the bar (video-pip.tsx, video-pip-settings.tsx, pip-volume.tsx).

/// How it sounds and reads, and where in the film to go.
struct PipSettings: View {
    let model: PlayerModel

    var body: some View {
        PanelMenu(title: tr("floatingPlayer.playbackSettings")) { PipSettingsMenu(model: model) } label: {
            Image(systemName: "gearshape.fill").font(.system(size: 13, weight: .semibold))
        }
        .buttonStyle(BarButton(size: 30)).help(tr("floatingPlayer.playbackSettings")).accessibilityLabel(tr("floatingPlayer.playbackSettings"))
    }
}

private struct PipSettingsMenu: View {
    let model: PlayerModel
    private var state: PlayerState { model.state }

    var body: some View {
        PanelMenu(tr("Audio")) {
            ForEach(state.audioTracks) { t in PanelChoice(TrackWords.audio(t).title, on: t.selected) { model.pickAudio(t) } }
        }
        PipOutputs(model: model)
        PanelMenu(tr("Subtitles")) {
            PanelChoice(tr("Off"), on: !state.subtitleTracks.contains(where: \.selected)) { model.pickSubtitle(nil) }
            ForEach(state.subtitleTracks) { t in PanelChoice(TrackWords.audio(t).title, on: t.selected) { model.pickSubtitle(t) } }
        }
        PanelMenu(title: tr("floatingPlayer.playbackSpeed")) {
            ForEach([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { s in PanelChoice(speedText(s), on: abs(model.speed - s) < 0.001) { model.setSpeed(s) } }
        } label: { PipLine(title: tr("floatingPlayer.playbackSpeed"), now: speedText(model.speed)) }
        PanelMenu(title: tr("floatingPlayer.subtitleDelay")) { PipDelay(model: model) } label: { PipLine(title: tr("floatingPlayer.subtitleDelay"), now: delayText(state.subtitleDelay)) }
        if !state.chapters.isEmpty {
            PanelMenu(tr("floatingPlayer.chapters")) {
                let now = state.chapters.lastIndex { $0.startMs <= model.atMs + 500 }
                ForEach(Array(state.chapters.enumerated()), id: \.offset) { i, c in
                    PanelChoice(clockText(Double(c.startMs) / 1000) + "  " + (c.title.isEmpty ? "\(i + 1)" : c.title), on: i == now) { model.go(to: Double(c.startMs) / 1000) }
                }
            }
        }
    }
}

/// A line that says what is set.
private struct PipLine: View {
    let title: String
    let now: String
    var body: some View {
        SpokenLabel(title: title, shown: HStack { Text(title); Spacer(minLength: 12); Text(now).monospacedDigit().foregroundStyle(Theme.inkSubtle).contentTransition(.numericText()) })
    }
}

/// A tenth of a second at a time, with the menu staying open.
private struct PipDelay: View {
    let model: PlayerModel

    var body: some View {
        let now = model.state.subtitleDelay
        PanelWords(delayText(now)).contentTransition(.numericText()).animation(Motion.quick, value: now)
        step(tr("Earlier"), "-0.1s", now - 0.1)
        step(tr("Later"), "+0.1s", now + 0.1)
        MenuRow(stays: true, press: { _ in model.moveSubtitles(to: 0) }) { SpokenLabel(title: tr("Reset"), shown: Text(tr("Reset"))) }.disabled(now == 0)
    }

    private func step(_ title: String, _ by: String, _ to: Double) -> some View {
        MenuRow(stays: true, press: { _ in model.moveSubtitles(to: min(max(to, -120), 120)) }) { PipLine(title: title, now: by) }
    }
}

/// "0:12 / 1:02:03", or only where it is while there is no room for more.
struct PipTime: View {
    let model: PlayerModel

    var body: some View {
        let at = clockText(model.scrubbing ?? model.state.position)
        ViewThatFits(in: .horizontal) {
            if let d = model.state.duration, d > 0 { Text("\(at) / \(clockText(d))").fixedSize() }
            Text(at).fixedSize()
        }
        .font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(.white.opacity(0.85))
    }
}
