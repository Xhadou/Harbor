import HarborKit
import HarborPlayer
import SwiftUI

/// The volume (volume-control.tsx): a slider to 100 % that grows under the pointer and says how
/// much, with a part for the boost once the volume is past that, amber to red.
struct VolumeControl: View {
    let model: PlayerModel
    /// Shorter where the bar has little room.
    var track: CGFloat = 128
    @State private var dragging = false
    @State private var near = false
    @State private var risen = false
    @State private var overBar = false
    /// Fixed for the length of a drag, so the point under the pointer keeps its value.
    @State private var boosted = false
    private var state: PlayerState { model.state }

    var body: some View {
        HStack(spacing: 6) {
            Button { model.setMuted(!state.muted); model.sayVolume() } label: {
                Image(systemName: posed.map { $0 == "muted" ? "speaker.slash.fill" : "speaker.wave.2.fill" } ?? Self.icon(state)).font(.system(size: 19, weight: .medium)).contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(BarButton()).help(state.muted ? tr("Unmute") : tr("Mute"))
            .overlay(alignment: .bottom) {
                if model.layout.volumeStyle == .vertical, near || risen || dragging, !model.tools.editing {
                    slider(upright: true)
                        .padding(.vertical, 18).padding(.horizontal, 6)
                        .darkGlass(in: .capsule)
                        // The gap below it counts as being on it.
                        .padding(.bottom, 6).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            // The player around it hears nothing of moves in here.
                            if case .active = phase { risen = true; model.activity() } else { risen = false }
                        }
                        .offset(y: -44)
                        .transition(.opacity.combined(with: .offset(y: 6)))
                }
            }
            .onHover { near = $0 }
            switch model.layout.volumeStyle {
            case .slider: slider(upright: false).padding(.trailing, 6)
            case .stepper:
                step("minus", tr("Volume down"), -5)
                Text("\(Int(shown.rounded()))%").font(Typeface.small.monospacedDigit()).frame(width: 40)
                step("plus", tr("Volume up"), 5)
            case .iconOnly, .vertical: EmptyView()
            }
            OutputButton(model: model)
        }
        .animation(Motion.quick, value: near || risen || dragging)
        .animation(Motion.quick, value: model.layout.volumeStyle)
    }

    static func icon(_ s: PlayerState) -> String {
        s.muted || s.volume == 0 ? "speaker.slash.fill" : s.volume < 34 ? "speaker.wave.1.fill" : s.volume < 67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }

    /// Past 100 %: amber, and red at the most.
    static func boost(_ percent: Double, most: Double) -> Color {
        let (r, g, b) = VolumeScale(most: most, boosted: true).color(percent)
        return Color(red: r, green: g, blue: b)
    }

    private func step(_ icon: String, _ label: String, _ by: Double) -> some View {
        Button { model.volume(by: by) } label: { Image(systemName: icon).font(.system(size: 13, weight: .semibold)) }
            .buttonStyle(BarButton(size: 32)).help(label).accessibilityLabel(label)
    }

    private var posed: String? { model.pose(.volume) }
    private var shown: Double { posed == "muted" ? 0 : posed != nil ? max(state.volume, 70) : state.muted ? 0 : state.volume }

    private func slider(upright: Bool) -> some View {
        let most = model.extras.volumeMax, now = shown
        let scale = VolumeScale(most: most, boosted: dragging ? boosted : now > 100.1)
        let at = track * scale.share(now), usual = track * VolumeScale.ordinary
        let grown = overBar || dragging, past = scale.boosted && now > 100.1
        let color = past ? Self.boost(now, most: most) : .white
        let high: CGFloat = grown ? 12 : 7, thumb: CGFloat = grown ? 19 : 14
        return ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.18)).frame(height: high)
            ZStack(alignment: .leading) {
                if scale.boosted {
                    LinearGradient(colors: [Color(hex: 0xF59E0B).opacity(0.18), Color(hex: 0xDC2626).opacity(0.26)], startPoint: .leading, endPoint: .trailing)
                        .frame(width: track - usual).offset(x: usual)
                }
                Rectangle().fill(.white.opacity(0.92)).frame(width: past ? usual : at)
                if past { LinearGradient(colors: [Color(hex: 0xF97316), color], startPoint: .leading, endPoint: .trailing).frame(width: at - usual).offset(x: usual) }
                if scale.boosted { Rectangle().fill(.white.opacity(0.4)).frame(width: 2).offset(x: usual - 1) }
            }
            .frame(width: track, height: high, alignment: .leading)
            .clipShape(Capsule())
            Circle().fill(color).frame(width: thumb, height: thumb).shadow(color: .black.opacity(0.5), radius: grown ? 5 : 2.5, y: grown ? 2 : 1).offset(x: at - thumb / 2)
        }
        .overlay(alignment: .leading) {
            Text("\(Int(now.rounded()))%")
                .font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(color)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.8)))
                .fixedSize()
                .rotationEffect(.degrees(upright ? 90 : 0))
                .frame(width: 0)
                .offset(x: at, y: grown || past ? (upright ? -34 : -25) : -21)
                .opacity(grown || past ? 1 : 0)
                .allowsHitTesting(false)
        }
        .frame(width: track, height: 32)
        .rotationEffect(.degrees(upright ? -90 : 0))
        .frame(width: upright ? 32 : track, height: upright ? track : 44)
        .contentShape(Rectangle())
        .onHover { overBar = $0 }
        .animation(.timingCurve(0.22, 0.61, 0.36, 1, duration: 0.2), value: grown)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                if !dragging { dragging = true; boosted = shown > 100.1 }
                model.setVolume(VolumeScale(most: most, boosted: boosted).percent(at: upright ? 1 - v.location.y / track : v.location.x / track))
                model.activity()
            }
            .onEnded { _ in dragging = false })
        .accessibilityElement()
        .accessibilityLabel(tr("Volume"))
        .accessibilityValue("\(Int(now.rounded()))%")
        .accessibilityAdjustableAction { model.volume(by: $0 == .increment ? 5 : -5) }
    }
}
