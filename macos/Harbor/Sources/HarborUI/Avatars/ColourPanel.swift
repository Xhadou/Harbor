import HarborKit
import SwiftUI

/// "Your colour": the ten, and any other out of a panel of its own (color-picker.tsx).
struct ColourPicker: View {
    let picked: String
    let pick: (String) -> Void
    var note = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GateLabel(text: tr("Your color"))
            ColourSwatches(picked: picked, pick: pick)
            if note {
                Text(tr("Used for your cursor in Watch Together, your draw color, and your name pill in chat."))
                    .font(.system(size: 12.5)).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct ColourSwatches: View {
    let picked: String
    let pick: (String) -> Void

    var body: some View {
        Flow(spacing: 10) {
            ForEach(Array(profileColours.enumerated()), id: \.element.hex) { i, c in
                let on = c.hex == picked.lowercased()
                Button { pick(c.hex) } label: {
                    Circle().fill(Color(css: c.hex)).frame(width: 26, height: 26)
                        .padding(4)
                        .background(Circle().strokeBorder(Theme.ink, lineWidth: 2).opacity(on ? 1 : 0))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(c.name)
                .accessibilityAddTraits(on ? .isSelected : [])
                .spot("colour.\(i)", radius: 20) { pick(c.hex) }
            }
            CustomColour(picked: picked, presets: profileColours.map(\.hex), pick: pick)
        }
        .animation(Motion.quick, value: picked)
    }
}

/// The pill beside the ready ones; says the colour when it is none of them.
struct CustomColour: View {
    let picked: String
    let presets: [String]
    var small = false
    let pick: (String) -> Void
    @State private var open = false
    @State private var keyed = false
    @State private var over = false

    var body: some View {
        let own = !presets.contains(picked.lowercased())
        Button { keyed = false; open.toggle() } label: {
            HStack(spacing: 7) {
                Circle().fill(Color(css: picked)).frame(width: small ? 11 : 14, height: small ? 11 : 14)
                    .overlay(Circle().strokeBorder(Theme.edge, lineWidth: 1))
                Text(own ? picked.uppercased() : tr("Custom")).font(.system(size: small ? 11.5 : 12.5, weight: .semibold)).monospacedDigit()
            }
            .foregroundStyle(own || open || over ? Theme.ink : Theme.inkMuted)
            .padding(.horizontal, small ? 9 : 12).frame(height: small ? 24 : 32)
            .background(Theme.ink.opacity(own || open ? 0.11 : over ? 0.09 : 0.06), in: .capsule)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .animation(Motion.quick, value: over)
        .panelPopover(isPresented: $open) { ColourPanel(picked: picked, keyed: keyed, pick: pick) }
        .spot("colour.own", radius: 16) { keyed = true; open = true }
    }
}

private struct ColourPanel: View {
    let picked: String
    let pick: (String) -> Void
    /// Opened with the keys: they go on here.
    let keyed: Bool
    @State private var mix: ColourMix
    @State private var typed: String
    @FocusState private var typing: Bool
    @Environment(\.layoutDirection) private var direction

    init(picked: String, keyed: Bool, pick: @escaping (String) -> Void) {
        self.picked = picked; self.pick = pick; self.keyed = keyed
        _mix = State(initialValue: ColourMix(picked))
        _typed = State(initialValue: picked.uppercased())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Slide(label: tr("Saturation and brightness"), value: tr("Saturation {s}%, brightness {v}%", ["s": Int((mix.saturation * 100).rounded()), "v": Int((mix.brightness * 100).rounded())]),
                  height: 144, first: keyed, at: { p in go(ColourMix(hue: mix.hue, saturation: p.x, brightness: 1 - p.y)) },
                  step: { x, y in go(ColourMix(hue: mix.hue, saturation: mix.saturation + x * 0.02, brightness: mix.brightness + y * 0.02)) }) { size in
                ZStack(alignment: .topLeading) {
                    LinearGradient(colors: [.white, Color(css: ColourMix(hue: mix.hue, saturation: 1, brightness: 1).hex)], startPoint: .leading, endPoint: .trailing)
                    LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                }
                .clipShape(.rect(cornerRadius: 8))
                .overlay(alignment: .topLeading) {
                    knob.offset(x: mix.saturation * size.width - 7, y: (1 - mix.brightness) * size.height - 7)
                }
            }
            Slide(label: tr("Hue"), value: "\(Int(mix.hue.rounded()))°", height: 18, at: { p in go(ColourMix(hue: p.x * 360, saturation: mix.saturation, brightness: mix.brightness)) },
                  step: { x, _ in go(ColourMix(hue: mix.hue + x * 3, saturation: mix.saturation, brightness: mix.brightness)) }) { size in
                LinearGradient(colors: [0xFF0000, 0xFFFF00, 0x00FF00, 0x00FFFF, 0x0000FF, 0xFF00FF, 0xFF0000].map { Color(hex: $0) }, startPoint: .leading, endPoint: .trailing)
                    .clipShape(.capsule)
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3).fill(.white).frame(width: 6, height: 22).shadow(color: .black.opacity(0.5), radius: 1)
                            .offset(x: mix.hue / 360 * size.width - 3)
                    }
            }
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 8).fill(Color(css: mix.hex)).frame(width: 36, height: 36)
                TextField("", text: $typed).textFieldStyle(.plain).font(.system(size: 13.5, design: .monospaced)).tint(Theme.ink).autocorrectionDisabled()
                    .focused($typing).modifier(GateWell(lit: typing)).accessibilityLabel(tr("Hex color"))
                    .onChange(of: typed) { _, t in if typing, let hex = ColourMix.whole(t) { mix = mix.follow(hex); pick(hex) } }
                    .onChange(of: typing) { _, on in if !on { typed = mix.hex.uppercased() } }
            }
        }
        // A colour field reads the same in every language.
        .environment(\.layoutDirection, .leftToRight)
        .padding(14)
        .frame(width: 280)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Custom color"))
        .onChange(of: picked) { _, now in mix = mix.follow(now); if !typing { typed = now.uppercased() } }
    }

    private var knob: some View {
        Circle().fill(Color(css: mix.hex)).frame(width: 14, height: 14).overlay(Circle().strokeBorder(.white, lineWidth: 2)).shadow(color: .black.opacity(0.55), radius: 1)
    }

    private func go(_ next: ColourMix) {
        guard next != mix else { return }
        mix = next
        typed = next.hex.uppercased()
        pick(next.hex)
    }
}

/// A field one drags in, or moves through with the arrows.
private struct Slide<Content: View>: View {
    let label: String
    let value: String
    let height: CGFloat
    var first = false
    let at: (CGPoint) -> Void
    let step: (Double, Double) -> Void
    @ViewBuilder let content: (CGSize) -> Content
    @FocusState private var focused: Bool

    var body: some View {
        GeometryReader { g in
            content(g.size)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                    at(CGPoint(x: min(1, max(0, d.location.x / g.size.width)), y: min(1, max(0, d.location.y / g.size.height))))
                })
        }
        .frame(height: height)
        .padding(3)
        .overlay(RoundedRectangle(cornerRadius: min(11, height / 2 + 3)).strokeBorder(Theme.ink.opacity(focused ? 0.7 : 0), lineWidth: 1.5))
        .padding(-3)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .task { if first { await claimKeys($focused) } }
        .onKeyPress(.leftArrow) { step(-1, 0); return .handled }
        .onKeyPress(.rightArrow) { step(1, 0); return .handled }
        .onKeyPress(.upArrow) { step(0, 1); return .handled }
        .onKeyPress(.downArrow) { step(0, -1); return .handled }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1, 0) }
    }
}
