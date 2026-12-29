import AppKit
import HarborKit
import HarborPlayer
import SwiftUI

// Where Harbor's sound comes out, picked over the film as the Mac's own Sound menu does it.

extension PlayerModel {
    /// "" is whatever the Mac plays through. The settings page has the same choice.
    func pickOutput(_ id: String) {
        if cast.holdsSound(trKey("video.cast.settings")) { return }
        AudioOutputs.remember(id, in: SoundOutputs.shared.list)
        remember("audioDevice", .string(id))
    }
}

struct OutputPanel: View {
    let model: PlayerModel
    private var outputs: SoundOutputs { .shared }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: tr("Output device"))
            PanelList(most: 360) {
                PanelRow(icon: "speaker.wave.2.fill", title: tr("System default"), detail: outputs.list.first { $0.id == outputs.system }?.name, chosen: outputs.chosen.isEmpty) { model.pickOutput("") }
                ForEach(outputs.list) { o in
                    PanelRow(icon: o.icon, title: o.name, chosen: outputs.chosen == o.id) { model.pickOutput(o.id) }
                        .transition(.opacity)
                }
                if outputs.missing {
                    // It is taken up again by itself.
                    PanelRow(icon: "speaker.slash", title: AudioOutputs.name(of: outputs.chosen), detail: tr("Not connected"), chosen: true, dim: true) {}
                        .transition(.opacity)
                }
            }
            PanelLine()
            PanelRow(icon: "gearshape", title: tr("Sound settings on this Mac"), ticks: false) {
                model.tools.closePanel()
                if let page = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") { NSWorkspace.shared.open(page) }
            }
            .padding(8)
        }
        .animation(Motion.quick, value: outputs.list)
        .animation(Motion.quick, value: outputs.chosen)
        .onAppear { outputs.listen() }
    }
}

/// Beside the volume: what the sound comes out of, by its own picture once it is something other than the Mac.
struct OutputButton: View {
    let model: PlayerModel
    private var tools: PlayerTools { model.tools }

    var body: some View {
        let now = SoundOutputs.shared.playing
        let label = [tr("Output device"), now?.name].compactMap(\.self).joined(separator: ": ")
        Button { if !tools.editing { tools.toggle(.output, from: .volume) } } label: {
            Image(systemName: now.map { $0.way == .builtIn ? "airplayaudio" : $0.icon } ?? "airplayaudio")
                .font(.system(size: 16, weight: .medium)).contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(BarButton(size: 36, lit: tools.panel == .output))
        .help(label).accessibilityLabel(label)
        .animation(Motion.quick, value: now)
        .onAppear { SoundOutputs.shared.listen() }
    }
}

/// The same for the small window's menu.
struct PipOutputs: View {
    let model: PlayerModel

    var body: some View {
        let outputs = SoundOutputs.shared
        PanelMenu(tr("Output device")) {
            PanelChoice(tr("System default"), on: outputs.chosen.isEmpty) { model.pickOutput("") }
            ForEach(outputs.list) { o in PanelChoice(o.name, on: outputs.chosen == o.id) { model.pickOutput(o.id) } }
        }
    }
}
