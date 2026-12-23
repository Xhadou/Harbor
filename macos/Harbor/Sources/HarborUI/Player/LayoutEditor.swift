import HarborKit
import SwiftUI

/// The bar over the film while the player's layout is being changed: what is put away, how the
/// volume and the time are shown, and the way back to the usual one.
struct LayoutEditor: View {
    let model: PlayerModel
    @State private var aimed = false

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Edit player layout")).font(.system(size: 17, weight: .bold))
                    Text(tr("Drag a control to where you want it.")).font(Typeface.small).foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                if let app = model.app {
                    LayoutPicker(model: app, say: { model.tools.tell($0, for: 5) }) { if model.layout != app.playerLayout { model.layout = app.playerLayout } }
                }
                Chip(title: tr("Done"), on: true) { model.tools.set { model.tools.editing = false } }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Hidden")).font(Typeface.small.weight(.semibold)).foregroundStyle(.white.opacity(0.55))
                FlowRow(spacing: 6) {
                    ForEach(model.layout.hidden, id: \.self) { c in
                        Text(tr(c.label)).font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).frame(height: 30)
                            .background(Capsule().fill(.white.opacity(0.13))).contentShape(Capsule())
                            .draggable(c.rawValue)
                            .onTapGesture { withAnimation(Motion.quick) { model.tools.editedControl = c } }
                            .accessibilityAddTraits(.isButton)
                    }
                    if model.layout.hidden.isEmpty { Text(tr("Drop here")).font(Typeface.small).foregroundStyle(.white.opacity(0.5)).frame(height: 30) }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(aimed ? 0.18 : 0.07)))
            .dropDestination(for: String.self) { items, _ in
                guard let c = items.first.flatMap(PlayerLayout.Control.init(rawValue:)) else { return false }
                withAnimation(Motion.quick) { model.layout.move(c, to: nil) }
                return true
            } isTargeted: { aimed = $0 }
            if let c = model.tools.editedControl { ControlInspector(model: model, control: c).transition(.opacity) }
            HStack(alignment: .top, spacing: 28) {
                choice(tr("Volume"), [(.slider, tr("Slider")), (.vertical, tr("Vertical")), (.stepper, tr("Buttons")), (.iconOnly, tr("Icon only"))], now: model.layout.volumeStyle) { model.layout.volumeStyle = $0 }
                choice(tr("Time"), [(.startEnd, tr("Length")), (.remaining, tr("Show remaining time")), (.elapsedOnly, tr("Elapsed only"))], now: model.layout.timeFormat) { model.layout.timeFormat = $0 }
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(.white)
        .padding(20).frame(width: 720)
        .darkGlass(in: .rect(cornerRadius: 20))
        .contentShape(Rectangle())
        .onTapGesture {}
    }

    private func choice<T: Hashable>(_ name: String, _ all: [(T, String)], now: T, pick: @escaping (T) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(name).font(Typeface.small.weight(.semibold)).foregroundStyle(.white.opacity(0.55))
            HStack(spacing: 6) { ForEach(all, id: \.0) { o in Chip(title: o.1, on: o.0 == now) { withAnimation(Motion.quick) { pick(o.0) } } } }
        }
    }
}
