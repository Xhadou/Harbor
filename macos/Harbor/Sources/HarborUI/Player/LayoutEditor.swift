import HarborKit
import SwiftUI

/// The bar over the film while the player's layout is being changed: what is put away, how the
/// volume and the time are shown, and the way back to the usual one.
struct LayoutEditor: View {
    let model: PlayerModel
    @State private var aimed = false
    /// It was just kept.
    @State private var saved = false

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Edit player layout")).font(.system(size: 17, weight: .bold))
                    Text(tr("Drag a control to where you want it.")).font(Typeface.small).foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                if let app = model.app {
                    LayoutPicker(model: app, say: { model.tools.tell($0, for: 5) }, draft: model.layoutUnsaved ? model.layout : nil) { if model.layout != app.playerLayout { model.layout = app.playerLayout } }
                }
                Chip(title: saved ? tr("Saved") : tr("Save"), on: model.layoutUnsaved || saved, action: save)
                    .disabled(!model.layoutUnsaved).opacity(model.layoutUnsaved || saved ? 1 : 0.45)
                    .keyboardShortcut("s", modifiers: .command)
                IconChip(icon: "xmark", label: tr("Close editor")) { model.tools.closeEditor() }
            }
            if model.tools.askUnsaved { unsaved.transition(.opacity) }
            // The bars above and below stay free to drop a control on, however low the window is.
            ViewThatFits(in: .vertical) {
                choices
                ScrollView { choices }.scrollIndicators(.automatic).scrollBounceBehavior(.basedOnSize)
            }
        }
        .foregroundStyle(.white)
        .padding(20).frame(maxWidth: 720)
        .darkGlass(in: .rect(cornerRadius: 20))
        .contentShape(Rectangle())
        .onTapGesture {}
        .padding(.top, 104).padding(.bottom, 128).padding(.horizontal, 16)
    }

    private func save() {
        guard model.keepLayout() else { return }
        withAnimation(Motion.quick) { saved = true; model.tools.askUnsaved = false }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(Motion.quick) { saved = false }
        }
    }

    private var unsaved: some View {
        let words = Text(tr("You have unsaved changes. Close the editor and discard them?")).font(.system(size: 13, weight: .medium))
        let answers = HStack(spacing: 8) {
            Chip(title: tr("Discard changes"), on: true) { model.discardLayout(); model.tools.closeEditor() }
            Chip(title: tr("Cancel")) { withAnimation(Motion.quick) { model.tools.askUnsaved = false } }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { words.fixedSize(); Spacer(minLength: 0); answers }
            VStack(alignment: .leading, spacing: 10) { words.fixedSize(horizontal: false, vertical: true); answers }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.12)))
    }

    /// The same bars while a channel or a watch party is on.
    private var scenes: some View {
        let all: [(PlayerLayout.Scene, String)] = [(.film, tr("Normal")), (.live, tr("Live TV")), (.together, tr("Together"))]
        return HStack(spacing: 6) {
            ForEach(all, id: \.0) { s in Chip(title: s.1, on: model.tools.scene == s.0) { withAnimation(Motion.quick) { model.tools.scene = s.0 } } }
            Spacer(minLength: 0)
        }
    }

    private var choices: some View {
        let scene = model.tools.scene, hidden = model.layout.hidden.filter { $0.stands(in: scene) }, panels = PlayerLayout.Panel.allCases.filter { $0.stands(in: scene) }
        return VStack(spacing: 14) {
            scenes
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Hidden")).font(Typeface.small.weight(.semibold)).foregroundStyle(.white.opacity(0.55))
                FlowRow(spacing: 6) {
                    ForEach(hidden, id: \.self) { c in
                        Text(tr(c.label)).font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).frame(height: 30)
                            .background(Capsule().fill(.white.opacity(model.tools.editedControl == c ? 0.35 : 0.13))).contentShape(Capsule())
                            .draggable(c.rawValue)
                            .onTapGesture { withAnimation(Motion.quick) { model.tools.editedControl = c } }
                            .accessibilityAddTraits(.isButton)
                    }
                    if hidden.isEmpty { Text(tr("Drop here")).font(Typeface.small).foregroundStyle(.white.opacity(0.5)).frame(height: 30) }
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
            if let p = model.tools.editedPanel { PanelInspector(model: model, panel: p).transition(.opacity) }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 28) { volume; time; Spacer(minLength: 0) }
                VStack(alignment: .leading, spacing: 14) { volume; time }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if !panels.isEmpty { VStack(alignment: .leading, spacing: 7) {
                Text(tr("Panels")).font(Typeface.small.weight(.semibold)).foregroundStyle(.white.opacity(0.55))
                FlowRow(spacing: 6) {
                    ForEach(panels, id: \.self) { p in
                        Chip(title: tr(p.label), on: model.tools.editedPanel == p) { withAnimation(Motion.quick) { model.tools.editedPanel = model.tools.editedPanel == p ? nil : p } }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading) }
        }
    }

    private var volume: some View {
        choice(tr("Volume"), [(.slider, tr("Slider")), (.vertical, tr("Vertical")), (.stepper, tr("Buttons")), (.iconOnly, tr("Icon only"))], now: model.layout.volumeStyle) { model.layout.volumeStyle = $0 }
    }
    private var time: some View {
        choice(tr("Time"), [(.startEnd, tr("Length")), (.remaining, tr("Show remaining time")), (.elapsedOnly, tr("Elapsed only"))], now: model.layout.timeFormat) { model.layout.timeFormat = $0 }
    }

    private func choice<T: Hashable>(_ name: String, _ all: [(T, String)], now: T, pick: @escaping (T) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(name).font(Typeface.small.weight(.semibold)).foregroundStyle(.white.opacity(0.55))
            HStack(spacing: 6) { ForEach(all, id: \.0) { o in Chip(title: o.1, on: o.0 == now) { withAnimation(Motion.quick) { pick(o.0) } } } }
        }
    }
}

/// Where the picked panel stands, and whether it shows.
private struct PanelInspector: View {
    let model: PlayerModel
    let panel: PlayerLayout.Panel

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { name; Spacer(minLength: 8); places; marks }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) { name; Spacer(minLength: 8); marks }
                FlowRow(spacing: 6) { places }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.07)))
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(tr(panel.label)).font(.system(size: 13, weight: .semibold))
            Text(panel == .episodes ? tr("Series tab") : tr("Watch Together panel")).font(Typeface.caption).foregroundStyle(.white.opacity(0.55))
        }
        .lineLimit(1).fixedSize()
    }

    @ViewBuilder private var places: some View {
        let now = model.layout[panel]
        if panel.atEdge {
            Chip(title: tr("Left edge"), on: now.isLeft) { change { $0.corner = .topLeft } }
            Chip(title: tr("Right edge"), on: !now.isLeft) { change { $0.corner = .topRight } }
        } else {
            ForEach(PlayerLayout.Panel.corners, id: \.self) { c in Chip(title: tr(c.label), on: now.corner == c) { change { $0.corner = c } } }
        }
    }

    @ViewBuilder private var marks: some View {
        let hidden = model.layout[panel].hidden
        IconChip(icon: hidden ? "eye" : "eye.slash", label: hidden ? tr("Show this panel") : tr("Hide this panel")) { change { $0.hidden.toggle() } }
        IconChip(icon: "xmark", label: tr("Deselect")) { withAnimation(Motion.quick) { model.tools.editedPanel = nil } }
    }

    private func change(_ work: (inout PlayerLayout.Placement) -> Void) {
        var p = model.layout[panel]
        work(&p)
        withAnimation(Motion.open) { model.layout[panel] = p }
    }
}

/// Where the panels will be, while the layout is being changed: most films have nothing in them.
struct PanelGhosts: View {
    let model: PlayerModel

    var body: some View {
        ZStack {
            ForEach(PlayerLayout.Panel.allCases, id: \.self) { p in
                let place = model.layout[p]
                if !place.hidden, p.stands(in: model.tools.scene) {
                    ghost(p).padding(.horizontal, p.atEdge ? 0 : 28).padding(.top, 96).padding(.bottom, p.atEdge ? 96 : max(176, (place.isLeft ? model.bars.left : model.bars.right) + 14))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: p.atEdge ? (place.isLeft ? .leading : .trailing) : place.alignment)
                        .transition(.opacity)
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func ghost(_ p: PlayerLayout.Panel) -> some View {
        let picked = model.tools.editedPanel == p, place = model.layout[p], faces = model.layout[.avatars]
        return Button { withAnimation(Motion.quick) { model.tools.editedPanel = picked ? nil : p } } label: {
            Group {
                switch p {
                case .avatars:
                    HStack(spacing: 8) { ForEach(0..<3, id: \.self) { _ in Image(systemName: "person.crop.circle.fill").font(.system(size: 30)) } }.padding(8)
                case .chat:
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach([120.0, 84], id: \.self) { w in HStack(spacing: 7) { Circle().frame(width: 16, height: 16); Capsule().frame(width: w, height: 9) } }
                    }
                    .padding(12)
                case .episodes: UpNextTab.words.padding(.vertical, 16).padding(.horizontal, 9)
                }
            }
            .foregroundStyle(.white.opacity(picked ? 0.95 : 0.6))
            .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(picked ? 0.35 : 0.12)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Both can be in one corner.
        .padding(place.isTop ? .top : .bottom, p == .chat && !faces.hidden && faces.corner == place.corner ? 58 : 0)
        .help(tr(p.label)).accessibilityLabel(tr(p.label))
    }
}

/// The way to the show's episodes, faint at the edge of the picture while the bars are up.
struct UpNextTab: View {
    let model: PlayerModel
    @State private var over = false

    var body: some View {
        let left = model.layout[.episodes].isLeft
        let shape = UnevenRoundedRectangle(topLeadingRadius: left ? 0 : 14, bottomLeadingRadius: left ? 0 : 14, bottomTrailingRadius: left ? 14 : 0, topTrailingRadius: left ? 14 : 0)
        Button { model.tools.set { model.tools.closePanel(); model.tools.episodes = true } } label: {
            Self.words.foregroundStyle(.white).padding(.vertical, 16).padding(.horizontal, over ? 12 : 9)
                .background(shape.fill(.black.opacity(0.45))).glassEffect(.regular, in: shape)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .opacity(over ? 1 : 0.55)
        .onHover { over = $0 }
        .animation(.easeOut(duration: 0.2), value: over)
        .help(tr("Episodes")).accessibilityLabel(tr("Up Next"))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: left ? .leading : .trailing)
        .environment(\.layoutDirection, .leftToRight)
    }

    static var words: some View {
        VStack(spacing: 9) {
            Image(systemName: "rectangle.stack.fill").font(.system(size: 13, weight: .semibold))
            SideText(text: tr("Up Next"))
        }
    }
}

/// A word read from the bottom up.
private struct SideText: View {
    let text: String
    var body: some View {
        Turned { Text(text).font(.system(size: 11, weight: .semibold)).fixedSize().rotationEffect(.degrees(-90)) }
    }

    private struct Turned: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let s = subviews.first?.sizeThatFits(.unspecified) ?? .zero
            return CGSize(width: s.height, height: s.width)
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: .unspecified)
        }
    }
}

extension PlayerLayout.Placement {
    var alignment: Alignment {
        switch corner {
        case .topLeft: .topLeading
        case .bottomLeft: .bottomLeading
        case .bottomRight: .bottomTrailing
        default: .topTrailing
        }
    }
}
