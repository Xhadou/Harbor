import HarborKit
import SwiftUI

/// How the subtitles look, changed while they show (sub-style-bar.tsx): the letters on top, the
/// looks the viewer keeps under them.
struct SubtitleLookBar: View {
    let model: PlayerModel
    @Environment(\.layoutDirection) private var direction
    private static let colours = ["#FFFFFF", "#FFE45E", "#9AE6B4", "#93C5FD", "#FCA5A5", "#C4B5FD"]

    private func put(_ field: String, _ value: JSON) { model.changeLook([field: value]) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                fonts
                line
                size
                IconChip(icon: "bold", label: tr("Bold"), on: model.subtitleLook.bold) { put("subBold", .bool(!model.subtitleLook.bold)) }
                line
                colours
                line
                IconChip(icon: "slider.horizontal.3", label: tr("More subtitle options"), on: model.tools.lookOptions) { model.tools.lookOptions.toggle() }
                    .popover(isPresented: Binding(get: { model.tools.lookOptions }, set: { model.tools.lookOptions = $0 }), arrowEdge: .bottom) { LookOptions(model: model).environment(\.layoutDirection, direction) }
                Chip(title: tr("Done"), on: true) { model.tools.set { model.tools.bar = nil } }
            }
            .padding(.horizontal, 18).frame(height: 54)
            Rectangle().fill(.white.opacity(0.1)).frame(height: 1)
            if let app = model.appModel {
                SavedLooksRow(looks: SavedLooks(app.store), settings: app.settings, naming: Binding(get: { model.tools.namingLook }, set: { model.tools.namingLook = $0 })) { model.changeLook($0) }
                    .padding(.horizontal, 14).frame(height: 50)
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .foregroundStyle(.white)
        .darkGlass(in: .rect(cornerRadius: 24))
        .modifier(IdleAway(seconds: 7, unless: model.tools.lookOptions || model.tools.namingLook) { model.tools.set { model.tools.bar = nil } })
        .onDisappear { model.tools.lookOptions = false }
    }

    private var fonts: some View {
        let look = model.subtitleLook, own = SubtitleFonts.listed(model.appModel?.settings)
        let name = own.first { $0.value == look.font }?.name ?? tr(SubtitleLook.fonts.first { $0.id == look.font }?.label ?? "Inter")
        return Menu {
            ForEach(SubtitleLook.fonts, id: \.id) { f in option(tr(f.label), f.id) }
            if !own.isEmpty { Divider() }
            ForEach(own) { f in option(f.name, f.value) }
        } label: {
            HStack(spacing: 5) {
                Text(name).font(.custom(look.family, fixedSize: 14)).lineLimit(1).frame(maxWidth: 150)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.55))
            }
            .padding(.horizontal, 4).frame(height: 28).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help(tr("Font"))
    }

    private func option(_ name: String, _ id: String) -> some View {
        Toggle(name, isOn: Binding(get: { model.subtitleLook.font == id }, set: { _ in put("subFontFamily", .string(id)) }))
    }

    private var size: some View {
        let now = model.subtitleLook.size
        return HStack(spacing: 8) {
            IconChip(icon: "textformat.size.smaller", label: tr("Smaller")) { put("subFontSize", .tidy(max(16, now - 1))) }
            Text("\(Int(now.rounded()))").font(.system(size: 13, weight: .semibold).monospacedDigit()).frame(width: 30)
                .contentTransition(.numericText()).animation(Motion.quick, value: now)
            IconChip(icon: "textformat.size.larger", label: tr("Larger")) { put("subFontSize", .tidy(min(120, now + 1))) }
        }
        .buttonRepeatBehavior(.enabled)
    }

    private var colours: some View {
        let now = model.subtitleLook.color.uppercased()
        return HStack(spacing: 10) {
            ForEach(Self.colours, id: \.self) { c in
                Button { put("subFontColor", .string(c)) } label: {
                    Circle().fill(Color(css: c)).frame(width: 20, height: 20)
                        .overlay { if now == c { Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(.black) } }
                        .scaleEffect(now == c ? 1.2 : 1)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(c)
                .animation(Motion.quick, value: now == c)
            }
            ColorPicker("", selection: Binding(get: { Color(css: model.subtitleLook.color) }, set: { if let hex = $0.hex { put("subFontColor", .string(hex)) } }), supportsOpacity: false)
                .labelsHidden().help(tr("Custom color"))
        }
    }

    private var line: some View { Rectangle().fill(.white.opacity(0.14)).frame(width: 1, height: 22) }
}

/// The edge of the letters and where they stand (advanced-menu.tsx).
private struct LookOptions: View {
    let model: PlayerModel
    /// What a styled subtitle was left before "Override embedded styles", to go back to.
    @State private var before = "no"

    var body: some View {
        let look = model.subtitleLook, forced = ["force", "strip"].contains(look.own)
        VStack(alignment: .leading, spacing: 14) {
            row(tr("Edge")) {
                Segments(options: [("shadow", tr("Shadow")), ("outline", tr("Outline")), ("box", tr("Box"))], picked: look.style) { model.changeLook(["subStyle": .string($0)]) }
            }
            if look.style == "outline" { row(tr("Thickness")) { stepper("subBorderSize", look.borderSize, by: 0.5, in: 1...6) } }
            row(tr("Position")) {
                HStack(spacing: 6) {
                    IconChip(icon: "chevron.up", label: tr("Raise subtitles")) { model.changeLook(["subMarginY": .tidy(min(100, look.marginY + 2))]) }
                    IconChip(icon: "chevron.down", label: tr("Lower subtitles")) { model.changeLook(["subMarginY": .tidy(max(0, look.marginY - 2))]) }
                }
            }
            row(tr("Align")) {
                Segments(options: [("left", tr("Left")), ("center", tr("Center")), ("right", tr("Right"))], picked: look.alignX) { model.changeLook(["subAlignX": .string($0)]) }
                    .environment(\.layoutDirection, .leftToRight) // left is left in every language
            }
            row(tr("Line spacing")) { stepper("subLineSpacing", look.spacing, by: 1, in: 0...12) }
            row(tr("Override embedded styles")) {
                WhiteSwitch(on: forced) {
                    if !forced { before = look.own }
                    model.changeLook(["subAssOverride": .string(forced ? before : "force")])
                }
            }
        }
        .padding(18)
        .frame(width: 380)
        .animation(Motion.quick, value: look.style)
        .preferredColorScheme(.dark)
    }

    private func row(_ name: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack(spacing: 14) {
            Text(name).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            control()
        }
    }

    private func stepper(_ field: String, _ now: Double, by step: Double, in range: ClosedRange<Double>) -> some View {
        func go(_ d: Double) { model.changeLook([field: .tidy(min(max(now + d, range.lowerBound), range.upperBound))]) }
        return HStack(spacing: 8) {
            IconChip(icon: "minus", label: "−") { go(-step) }
            Text(now.formatted(.number.precision(.fractionLength(0...1)))).font(.system(size: 13, weight: .semibold).monospacedDigit()).frame(width: 30)
            IconChip(icon: "plus", label: "+") { go(step) }
        }
    }
}

/// The looks the viewer keeps: a click puts one on, the button keeps the present one
/// (looks-cluster.tsx).
struct SavedLooksRow: View {
    let looks: SavedLooks
    let settings: JSON.Object?
    @Binding var naming: Bool
    /// The chips stand next to the button, at the end of the line, and take more lines where they need them.
    var trailing = false
    let apply: ([String: JSON]) -> Void
    @State private var list: [SavedLook] = []
    @State private var picked: String?
    @State private var draft = ""
    @FocusState private var typing: Bool
    @Environment(\.settingsLeaveField) private var leaveField

    var body: some View {
        let now = list.first { $0.id == picked }, changed = now.map { !$0.matches(settings) } ?? false
        ZStack {
            if naming { field.transition(.opacity) } else {
                HStack(spacing: 6) {
                    if trailing { Spacer(minLength: 0) }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { chips(changed) }
                        if trailing { Flow(spacing: 6) { chips(changed) } } else {
                            ScrollView(.horizontal) { HStack(spacing: 6) { chips(changed) } }.scrollIndicators(.hidden)
                        }
                    }
                    if !trailing { Spacer(minLength: 8) }
                    if let now, !changed {
                        Label(tr("Saved"), systemImage: "checkmark").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.5)).id(now.id)
                    } else if let now {
                        SyncButton(tr("Override {name}", ["name": now.name]), icon: "checkmark", main: true) { looks.replace(now.id, settings); read() }
                            .help(tr("Overwrite {name} with this look", ["name": now.name]))
                    }
                    if list.count < SavedLooks.most {
                        if now == nil { SyncButton(tr("Save look"), icon: "plus", main: true, action: begin).help(tr("Save this look")) }
                        else { IconChip(icon: "plus", label: tr("Save as a new look"), action: begin) }
                    }
                }
                .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: 660)
        .animation(Motion.quick, value: naming)
        .animation(Motion.quick, value: list)
        .animation(Motion.quick, value: picked)
        .animation(Motion.quick, value: changed)
        .onAppear { read() }
        .onChange(of: naming) { if !naming { leaveField() } }
        .onDisappear { naming = false }
    }

    private func chips(_ changed: Bool) -> some View {
        ForEach(list) { l in
            let on = l.id == picked
            Chip(title: on && changed ? "\(l.name) •" : l.name, on: on && !changed) { picked = l.id; apply(l.values) }
                .help(tr("Click to apply · Right-click to delete"))
                .accessibilityHint(on && changed ? tr("unsaved changes") : "")
                .contextMenu { Button(tr("Remove {name}", ["name": l.name]), role: .destructive) { looks.remove(l.id); if on { picked = nil }; read() } }
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
        }
    }

    private var field: some View {
        HStack(spacing: 8) {
            TextField(list.isEmpty ? tr("Name your look") : tr("New look name"), text: $draft)
                .textFieldStyle(.plain).tint(.white).font(.system(size: 13, weight: .medium)).focused($typing)
                .onSubmit(save)
                .onExitCommand { naming = false }
                .padding(.horizontal, 12).frame(height: 31)
                .background(Capsule().fill(.white.opacity(0.12)))
            SyncButton(tr("Save"), icon: "checkmark", main: true, action: save)
                .opacity(draft.trimmingCharacters(in: .whitespaces).isEmpty ? 0.45 : 1)
            IconChip(icon: "xmark", label: tr("common.cancel")) { naming = false }
        }
        .onAppear { typing = true }
        .onDisappear { draft = "" }
    }

    private func begin() { draft = ""; naming = true }

    private func save() {
        guard let made = looks.add(draft, settings) else { return }
        picked = made.id
        naming = false
        read()
    }

    private func read() {
        list = looks.all
        if !list.contains(where: { $0.id == picked }) { picked = list.first { $0.matches(settings) }?.id }
    }
}
