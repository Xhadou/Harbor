import HarborKit
import SwiftUI

/// Speeds and the sleep timer side by side (speed-menu.tsx). Customize adds the viewer's own and
/// takes them away; the pin says which speed a title starts at.
struct SpeedPanel: View {
    let model: PlayerModel
    @State private var editing = false

    var body: some View {
        let extras = model.extras
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    PanelHeader(title: tr("Playback speed"))
                    PanelList {
                        ForEach(extras.allSpeeds, id: \.self) { s in speed(s, own: extras.speeds.contains(s)) }
                    }
                    if editing {
                        PresetField(hint: tr("e.g. 1.35")) { text, _ in
                            guard let next = OwnPresets.speed(text, to: extras.speeds) else { return false }
                            model.remember("customPlaybackSpeeds", .array(next.map { JSON($0) }))
                            return true
                        }
                    }
                }
                .frame(width: 192)
                Rectangle().fill(.white.opacity(0.1)).frame(width: 1)
                VStack(alignment: .leading, spacing: 0) {
                    TimelineView(.periodic(from: .now, by: 1)) { t in
                        PanelHeader(title: tr("Sleep timer")) {
                            if let left = model.sleep.left(t.date) { Text(clockText(Double(left))).font(Typeface.small.monospacedDigit()).foregroundStyle(.white.opacity(0.7)) }
                        }
                    }
                    PanelList {
                        ForEach(extras.allSleepMinutes, id: \.self) { m in minutes(m, own: extras.sleepMinutes.contains(m)) }
                        PanelRow(title: model.request.title.isMovie ? tr("End of film") : tr("End of episode"), chosen: model.sleep == .episodes(1)) { model.sleep = .episodes(1) }
                        if !model.request.title.isMovie { PanelRow(title: tr("End of next episode"), chosen: model.sleep == .episodes(2)) { model.sleep = .episodes(2) } }
                        if model.sleep != .off, !editing { PanelRow(title: tr("Cancel timer")) { model.sleep = .off } }
                    }
                    if editing {
                        PresetField(hint: tr("e.g. 20"), units: [tr("min"), tr("hr")]) { text, unit in
                            guard let next = OwnPresets.minutes(text, hours: unit == 1, to: extras.sleepMinutes) else { return false }
                            model.remember("customSleepMinutes", .array(next.map { JSON($0) }))
                            return true
                        }
                    }
                }
            }
            Rectangle().fill(.white.opacity(0.1)).frame(height: 1)
            HStack {
                Spacer()
                Chip(title: editing ? tr("Done") : tr("Customize"), on: editing) { withAnimation(Motion.quick) { editing.toggle() } }
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
        }
    }

    private func speed(_ s: Double, own: Bool) -> some View {
        let first = abs(s - (model.appModel?.defaultSpeed ?? 1)) < 0.01
        return PanelRow(title: s == 1 ? tr("Normal") : speedText(s), chosen: abs(model.speed - s) < 0.01) { model.setSpeed(s) } trailing: {
            if editing, own {
                RowSign(icon: "xmark", label: tr("Remove preset")) { model.remember("customPlaybackSpeeds", .array(model.extras.speeds.filter { $0 != s }.map { JSON($0) })) }
            } else {
                RowSign(icon: first ? "pin.fill" : "pin", label: first ? tr("Default speed") : tr("Set as default speed"), strong: first) {
                    if !first { model.remember("defaultPlaybackSpeed", JSON(s)) }
                }
            }
        }
    }

    private func minutes(_ m: Int, own: Bool) -> some View {
        PanelRow(title: SleepTimer.label(minutes: m), chosen: { if case .at(_, m) = model.sleep { true } else { false } }()) {
            model.sleep = .at(Date().addingTimeInterval(Double(m) * 60), minutes: m)
        } trailing: {
            if editing, own {
                RowSign(icon: "xmark", label: tr("Remove preset")) { model.remember("customSleepMinutes", .array(model.extras.sleepMinutes.filter { $0 != m }.map { JSON($0) })) }
            }
        }
    }
}

/// A small sign at the end of a line, with something of its own to do.
private struct RowSign: View {
    let icon: String
    let label: String
    var strong = false
    let action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(strong ? 0.95 : over ? 0.9 : 0.35))
                .frame(width: 26, height: 26).background(Circle().fill(.white.opacity(over && !strong ? 0.14 : 0))).contentShape(Circle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
        .onHover { over = $0 }
        .animation(.easeOut(duration: 0.14), value: over)
    }
}

/// A number of the viewer's own, taken with Return or the plus; one that can't be added stays.
private struct PresetField: View {
    let hint: String
    var units: [String] = []
    let add: (String, Int) -> Bool
    @State private var text = ""
    @State private var unit = 0
    @State private var over = false

    var body: some View {
        HStack(spacing: 6) {
            TextField(hint, text: $text).textFieldStyle(.plain).font(.system(size: 13)).onSubmit(submit)
            if units.isEmpty { Text("×").font(Typeface.small).foregroundStyle(.white.opacity(0.55)) } else {
                HStack(spacing: 0) {
                    ForEach(Array(units.enumerated()), id: \.offset) { i, u in
                        Button { withAnimation(Motion.quick) { unit = i } } label: {
                            Text(u).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(unit == i ? 1 : 0.5))
                                .padding(.horizontal, 7).frame(height: 20).background(Capsule().fill(.white.opacity(unit == i ? 0.2 : 0))).contentShape(Capsule())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(unit == i ? .isSelected : [])
                    }
                }
            }
            Button(action: submit) {
                Image(systemName: "plus").font(.system(size: 11, weight: .bold)).frame(width: 24, height: 24).background(Circle().fill(.white.opacity(over ? 0.24 : 0.13))).contentShape(Circle())
            }
            .buttonStyle(.plain).help(tr("Add preset")).accessibilityLabel(tr("Add preset")).onHover { over = $0 }
        }
        .padding(.leading, 12).padding(.trailing, 6).frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.07)))
        .padding(.horizontal, 8).padding(.bottom, 10)
        .transition(.opacity)
    }

    private func submit() { if add(text, unit) { text = "" } }
}
