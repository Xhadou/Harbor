import AppKit
import HarborKit
import SwiftUI

/// How subtitles look with the settings below, over the picture at the top of Home.
struct SubtitlePreviewPart: View {
    let model: AppModel
    @State private var size = CGSize(width: 860, height: 300)
    /// Counts up once a font of the viewer's own can be drawn from.
    @State private var fonts = 0

    var body: some View {
        let look = SubtitleLook(settings: model.settings), one = size.width * 9 / 16 / 720
        LinearGradient(colors: [Color(white: 0.24), Color(white: 0.1)], startPoint: .top, endPoint: .bottom)
        // Over it, not beside it: a picture as wide as the last measure would keep the page from narrowing.
        .overlay {
            RemoteImage(model.home.hero.first?.backdrop, width: size.width, height: size.height)
                .frame(width: size.width, height: size.height).clipped()
        }
        .overlay(alignment: .bottom) {
            SubtitleSample(look: look, one: one).id(fonts)
                .frame(maxWidth: .infinity, alignment: look.alignX == "left" ? .leading : look.alignX == "right" ? .trailing : .center)
                .padding(.horizontal, 25 * one)
                .padding(.bottom, min(look.marginY * one * 8.2, size.height * 0.7))
                .environment(\.layoutDirection, .leftToRight)
        }
        .frame(height: min(300, max(190, size.width * 300 / 860)))
        .frame(maxWidth: .infinity)
        .clipShape(.rect(cornerRadius: 14))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .task {
            guard look.font.hasPrefix("custom:") else { return }
            let kept = model.subtitleFonts
            await Task.detached { kept.register() }.value
            fonts += 1
        }
        .accessibilityHidden(true)
    }
}

/// The words as mpv draws them: `one` is a line of its 720.
private struct SubtitleSample: View {
    let look: SubtitleLook
    let one: CGFloat

    var body: some View {
        let box = look.style == "box", edge = look.style == "outline" ? look.borderSize * one : 0
        words(Color(css: look.color))
            .background {
                ForEach(0..<(edge > 0 ? 16 : 0), id: \.self) { i in
                    let a = Double(i) / 16 * 2 * .pi
                    words(Color(css: look.borderColor)).offset(x: cos(a) * edge, y: sin(a) * edge)
                }
            }
            .shadow(color: .black.opacity(look.style == "shadow" ? 0.95 : 0), radius: 1.2 * one, x: 1.4 * one, y: 1.4 * one)
            .padding(.horizontal, box ? 8 * one : 0).padding(.vertical, box ? 4 * one : 0)
            .background(Color(css: look.boxColor).opacity(box ? look.boxOpacity : 0))
            .opacity(look.opacity)
    }

    private func words(_ color: Color) -> some View {
        Text(tr("This is how your subtitles will look."))
            .font(.custom(look.family, fixedSize: min(4, max(0.4, look.size / 32)) * 32 * one).weight(look.bold ? .bold : .regular))
            .kerning(look.spacing * one)
            .foregroundStyle(color)
            .multilineTextAlignment(.center)
    }
}

/// Settings › Video tuning › Picture: looks to start from and a slider for each adjustment.
struct DialsPart: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 12) {
                SettingHeading(group: tr("One-tap looks")).padding(.top, 14)
                Grid2 {
                    ForEach(PictureLook.all) { look in
                        LookCard(look: look, on: PictureDial.all.allSatisfy { (model.tweak($0.key) ?? "") == (look.values[$0.key] ?? "") }) {
                            model.setTweaks(look.changes)
                        }
                    }
                }
            }
            SettingLines {
                ForEach(PictureDial.all) { d in
                    let now = model.tweak(d.key).flatMap(Double.init) ?? 0
                    let put: (Double) -> Void = { v in
                        let r = min(max((v / d.step).rounded() * d.step, d.range.lowerBound), d.range.upperBound)
                        model.setTweaks([d.key: abs(r) < 0.001 ? nil : JSON.tidy(r).text])
                    }
                    SettingLine(id: "mpvTweaks.\(d.key)", title: tr(d.label), desc: tr(d.desc), step: { put(now + Double($0) * d.step) }) {
                        SliderControl(value: now, range: d.range, step: d.step, text: now.formatted(.number.precision(.fractionLength(0...2)).sign(strategy: d.range.lowerBound < 0 ? .always(includingZero: false) : .automatic)), slide: put)
                    }
                }
            }
            Button(tr("Reset picture")) { model.setTweaks(Dictionary(uniqueKeysWithValues: PictureDial.all.map { ($0.key, nil) })) }
                .buttonStyle(.setting)
                .disabled(PictureDial.all.allSatisfy { model.tweak($0.key) == nil })
        }
    }
}

/// Two side by side.
private struct Grid2<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), alignment: .top)], spacing: 12) { content }
    }
}

private struct LookCard: View {
    let look: PictureLook
    let on: Bool
    let pick: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: pick) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr(look.label)).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(tr(look.desc)).font(.system(size: 12.5)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Dot(on: on)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
            .background(hovered || on ? Theme.raised : Theme.elevated, in: .rect(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.15), value: hovered)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Lines of mpv.conf, which win over the rest of Video tuning.
struct MpvOptionsPart: View {
    let model: AppModel
    @State private var draft = ""
    @FocusState private var typing: Bool
    @Environment(\.settingsLeaveField) private var leave

    var body: some View {
        let count = MpvTuning.lines(draft).count
        let typed = draft.split(whereSeparator: \.isNewline).count { l in
            let t = l.trimmingCharacters(in: .whitespaces)
            return !t.isEmpty && !t.hasPrefix("#")
        }
        VStack(alignment: .leading, spacing: 12) {
            TextEditor(text: $draft)
                .font(.system(size: 13, design: .monospaced))
                .scrollContentBackground(.hidden)
                .focused($typing)
                .onExitCommand { typing = false; leave() }
                .environment(\.layoutDirection, .leftToRight)
                .padding(12)
                .frame(height: 220)
                .background(Theme.fillWell, in: .rect(cornerRadius: 12))
            HStack(spacing: 14) {
                Text(count == 0 ? tr("No custom options. Harbor uses your video settings.") : count == 1 ? tr("1 option formatted correctly") : tr("{n} options formatted correctly", ["n": count]))
                    .foregroundStyle(Theme.inkMuted)
                if typed > count {
                    Text(typed - count == 1 ? tr("1 line skipped (not valid)") : tr("{n} lines skipped (not valid)", ["n": typed - count])).foregroundStyle(Theme.danger)
                }
            }
            .font(.system(size: 13))
        }
        .onAppear { draft = model.setting("mpvExtraOptions")?.text ?? "" }
        .onChange(of: draft) { _, d in if typing { model.change("mpvExtraOptions", .string(d)) } }
    }
}

/// Settings › Shortcuts: each action's key, changed by pressing another (hotkeys-panel.tsx).
struct ShortcutsPart: View {
    let model: AppModel
    @State private var capture = KeyCapture()

    var body: some View {
        let picked = Hotkeys.picked(model.settings)
        let own = Hotkeys.everything.filter { picked[$0.id] != nil && picked[$0.id] != $0.standard }.count
        VStack(alignment: .leading, spacing: 30) {
            HStack(alignment: .top) {
                Text(tr("Click any binding to rebind it. Press Esc while capturing to cancel. Shift counts, so K and Shift+K can do different things."))
                    .font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).lineSpacing(2).frame(maxWidth: 560, alignment: .leading)
                Spacer()
                if own > 0 { Button(tr("Reset all ({n})", ["n": own])) { reset(own) }.buttonStyle(.setting) }
            }
            ForEach(groups, id: \.self) { g in
                VStack(alignment: .leading, spacing: 10) {
                    SettingHeading(group: tr(g))
                    SettingLines { ForEach(Hotkeys.everything.filter { $0.group == g }) { line($0, picked) } }
                }
            }
        }
        .onDisappear { capture.stop() }
    }

    private var groups: [String] {
        var seen = Set<String>()
        return Hotkeys.everything.map(\.group).filter { seen.insert($0).inserted }
    }

    private func line(_ k: Hotkey, _ picked: [String: String]) -> some View {
        let binding = Hotkeys.binding(k, picked), on = capture.id == k.id
        return SettingLine(id: "key.\(k.id)", title: tr(k.label), desc: on ? capture.taken ?? tr(k.desc) : tr(k.desc), press: { start(k) }) {
            HStack(spacing: 6) {
                if picked[k.id] != nil, !on {
                    SettingIcon(symbol: "arrow.counterclockwise", label: tr("Reset")) { model.change(Hotkeys.field, .object(Hotkeys.setting(model.settings, k.id, to: nil))) }
                }
                Button { on ? capture.stop() : start(k) } label: {
                    Text(on ? tr("Press a key…") : binding.isEmpty ? "–" : Keymap.display(binding))
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(on ? Theme.canvas : Theme.ink)
                        .padding(.horizontal, 12).frame(minWidth: 44).frame(height: 30)
                        .background(on ? Theme.ink : Theme.elevated, in: .rect(cornerRadius: 8))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Change the shortcut for {name}", ["name": tr(k.label)]))
            }
            .animation(Motion.quick, value: on)
        }
    }

    private func start(_ k: Hotkey) {
        capture.start(k.id) { press in
            if press == "Escape", k.standard != "Escape" { return nil }
            let picked = Hotkeys.picked(model.settings)
            if let other = Hotkeys.everything.first(where: { $0.id != k.id && Hotkeys.binding($0, picked) == press }) {
                return tr("{key} is used for {action}. Press another key or cancel.", ["key": Keymap.display(press), "action": tr(other.label)])
            }
            model.change(Hotkeys.field, .object(Hotkeys.setting(model.settings, k.id, to: press)))
            return nil
        }
    }

    private func reset(_ n: Int) {
        let model = model
        model.center.confirm(tr("Reset keyboard shortcuts?"), tr("Your {n} custom shortcuts will return to their defaults.", ["n": n]), tr("Reset shortcuts")) {
            var map = model.settings?[Hotkeys.field]?.object ?? JSON.Object()
            for k in Hotkeys.everything { map[k.id] = nil }
            model.change(Hotkeys.field, .object(map))
        }
    }
}

/// Takes the next key pressed, before anything else in the window sees it.
@MainActor
@Observable
final class KeyCapture {
    private(set) var id: String?
    /// Why the last key can't be had.
    private(set) var taken: String?
    @ObservationIgnored private var monitor: Any?
    /// A key is being picked, somewhere.
    static private(set) var busy = false

    /// `take` answers with why it can't use the key, or nil when it is done.
    func start(_ id: String, take: @escaping (String) -> String?) {
        stop()
        self.id = id
        Self.busy = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.id != nil else { return }
                self.taken = take(event.webKey)
                if self.taken == nil { self.stop() }
            }
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        id = nil
        taken = nil
        Self.busy = false
    }
}

extension NSEvent {
    /// The press as the web names it, with its modifiers: "shift+k", "ArrowLeft".
    var webKey: String {
        let named: [UInt16: String] = [
            53: "Escape", 36: "Enter", 76: "Enter", 51: "Backspace", 117: "Delete", 48: "Tab", 49: " ", 123: "ArrowLeft", 124: "ArrowRight",
            125: "ArrowDown", 126: "ArrowUp", 115: "Home", 119: "End", 116: "PageUp", 121: "PageDown",
        ]
        let m = modifierFlags
        return Hotkeys.name(named[keyCode] ?? charactersIgnoringModifiers ?? "", control: m.contains(.control), shift: m.contains(.shift),
                            option: m.contains(.option), command: m.contains(.command))
    }
}
