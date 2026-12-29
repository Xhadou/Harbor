import HarborKit
import SwiftUI

/// The maps a title is played on, drawn from above, once they are asked for (esports-map.tsx).
struct MapExplorer: View {
    let model: AppModel
    let title: Esports.Title
    let maps: [SportsData.EsportsMap]
    let width: CGFloat
    @State private var open = false
    @State private var picked: String?
    @State private var level = 0
    @State private var zoom: CGFloat = 1
    @State private var place = CGSize.zero
    @GestureState private var drag = CGSize.zero

    var body: some View {
        if let map = maps.first(where: { $0.id == picked }) ?? maps.first {
            let turn = { withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { open.toggle() } }
            VStack(alignment: .leading, spacing: 16) {
                Button(action: turn) {
                    HStack(spacing: 14) {
                        Image(systemName: "map").font(.system(size: 18)).foregroundStyle(Theme.inkMuted)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("Map explorer")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                            Text(verbatim: maps.count > 1 ? tr("Explore maps") : map.name).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.inkSubtle).rotationEffect(.degrees(open ? 180 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).spot("maps", radius: 14, press: turn)
                if open { explorer(map).transition(.opacity) }
            }
            .slab()
        }
    }

    private func explorer(_ map: SportsData.EsportsMap) -> some View {
        let side = min(width - 36, 560)
        return VStack(alignment: .leading, spacing: 14) {
            PartPicker(model: model, parts: maps.map { ($0.id, $0.name) }, part: Binding(get: { map.id }, set: { picked = $0; level = 0; zoom = 1; place = .zero }))
            let layers = map.layers ?? [], layer = layers.isEmpty ? nil : layers[min(level, layers.count - 1)]
            if layers.count > 1 {
                PartPicker(model: model, parts: layers.enumerated().map { ($0.offset, tr($0.element.name)) }, part: Binding(get: { min(level, layers.count - 1) }, set: { level = $0 })).accessibilityLabel(tr("Map levels"))
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: map.name).font(Typeface.heading).foregroundStyle(Theme.ink)
                    Text(title == .valorant ? tr("Reference map. The event’s selected map is not supplied by this feed.") : tr("Reference map. Layout may differ by game patch.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    button("minus", tr("Zoom out"), zoom > 1) { set(zoom - 0.25) }
                    button("arrow.counterclockwise", tr("Reset zoom"), zoom > 1) { set(1) }
                    button("plus", tr("Zoom in"), zoom < 1.75) { set(zoom + 0.25) }
                }
            }
            let at = held(place.adding(drag), side)
            SportsMark([layer?.image ?? map.image, layer == nil ? map.fallbackImage : layer?.fallbackImage], size: side) {
                VStack(spacing: 10) {
                    Image(systemName: "map").font(.system(size: 34, weight: .light)).foregroundStyle(Theme.inkSubtle)
                    Text(tr("An overhead image is not available from this source.")).font(Typeface.body).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
                }
                .padding(24)
            }
            .id("\(map.id)|\(level)").transition(.opacity)
            .scaleEffect(zoom).offset(at)
            .frame(width: side, height: side)
            .background(Theme.fillWell)
            .clipShape(.rect(cornerRadius: Theme.cardRadius))
            .contentShape(Rectangle())
            .gesture(DragGesture().updating($drag) { v, s, _ in s = v.translation }.onEnded { v in place = held(place.adding(v.translation), side) }, isEnabled: zoom > 1)
            .accessibilityElement().accessibilityLabel(Text(verbatim: map.name)).accessibilityAddTraits(.isImage)
            Text(tr("Live player positions are not supplied by this feed.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            OutLink(label: tr("Map artwork source"), address: map.source)
        }
    }

    private func set(_ z: CGFloat) { withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { zoom = min(1.75, max(1, z)); if zoom == 1 { place = .zero } } }
    /// No further than the drawing's own edge.
    private func held(_ s: CGSize, _ side: CGFloat) -> CGSize {
        let most = side * (zoom - 1) / 2
        return CGSize(width: min(most, max(-most, s.width)), height: min(most, max(-most, s.height)))
    }
    private func button(_ symbol: String, _ name: String, _ on: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: symbol) }.buttonStyle(PillButton()).disabled(!on).opacity(on ? 1 : 0.4).help(name).accessibilityLabel(name).spot("map:\(symbol)", on: on, radius: 19, press: run)
    }
}

private extension CGSize { func adding(_ o: CGSize) -> CGSize { CGSize(width: width + o.width, height: height + o.height) } }
