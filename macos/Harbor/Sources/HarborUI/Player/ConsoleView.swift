import HarborKit
import HarborPlayer
import Observation
import SwiftUI

struct ConsoleView: View {
    let model: PlayerModel
    @State private var text = ""
    @State private var problems = false
    @FocusState private var focused: Bool
    private var log: ConsoleLog { model.console }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(tr("Playback console")).font(.system(size: 13, weight: .semibold))
                Spacer()
                Chip(title: tr("Problems only"), on: problems) { problems.toggle() }
                Chip(title: tr("Clear")) { log.clear() }
                IconChip(icon: "xmark", label: tr("Close")) { close() }
            }
            .padding(12)
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(log.lines.filter { !problems || $0.problem }) { l in
                        HStack(alignment: .top, spacing: 8) {
                            Text(l.time, format: .dateTime.hour().minute().second()).foregroundStyle(.white.opacity(0.4))
                            Text(l.from.isEmpty ? l.text : "\(l.from) \(l.text)").foregroundStyle(colour(l.level)).textSelection(.enabled)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .font(.system(size: 11.5, design: .monospaced))
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
            .defaultScrollAnchor(.bottom)
            PanelLine()
            TextField(tr("Type an mpv option, or help"), text: $text)
                .textFieldStyle(.plain).font(.system(size: 12.5, design: .monospaced)).focused($focused)
                .padding(.horizontal, 14).frame(height: 40)
                .onSubmit {
                    let line = text.trimmingCharacters(in: .whitespaces)
                    text = ""
                    if !line.isEmpty { log.run(line, on: model.player) }
                    focused = true
                }
                .onKeyPress(.upArrow) { if let t = log.step(-1) { text = t }; return .handled }
                .onKeyPress(.downArrow) { if let t = log.step(1) { text = t }; return .handled }
                // The key that opened it closes it again from an empty line.
                .onKeyPress("`") { if text.isEmpty { close(); return .handled }; return .ignored }
        }
        .foregroundStyle(.white)
        .frame(width: 620, height: 340)
        .background(RoundedRectangle(cornerRadius: 16).fill(.black.opacity(0.82)))
        .contentShape(Rectangle())
        .onTapGesture {}
        .onAppear {
            model.player.listen("info")
            log.open(with: TroubleDesk.shared.heard)
            focused = true
        }
        .onDisappear { model.player.listen("warn") }
    }

    private func close() { model.tools.set { model.tools.console = false } }

    private func colour(_ level: String) -> Color {
        switch level {
        case "fatal", "error": Theme.danger
        case "warn": Color(hex: 0xFFD60A)
        case "ask": .white
        default: .white.opacity(0.75)
        }
    }
}
