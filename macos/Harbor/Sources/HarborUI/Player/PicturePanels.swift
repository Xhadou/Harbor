import HarborKit
import SwiftUI

/// Dials, looks and the shape of the picture (picture-bar.tsx, aspect-menu.tsx).
struct PicturePanel: View {
    let model: PlayerModel
    private var picture: PictureModel { model.picture }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelHeader(title: tr("Picture")) {
                if !picture.dials.isPlain { Chip(title: tr("Reset")) { picture.look([:]) } }
            }
            PanelList(most: 480) {
                VStack(alignment: .leading, spacing: 14) {
                    FlowRow(spacing: 6) {
                        ForEach(PictureDials.looks, id: \.label) { l in
                            Chip(title: tr(l.label), on: picture.dials.look == l.label) { picture.look(picture.dials.look == l.label ? [:] : l.values) }
                        }
                    }
                    VStack(spacing: 8) { ForEach(PictureDials.dials) { DialRow(picture: picture, dial: $0) } }
                    PanelLine()
                    Text(tr("Aspect ratio")).font(.system(size: 13, weight: .semibold))
                    FlowRow(spacing: 6) {
                        ForEach(PictureFill.modes) { m in
                            Chip(title: tr(m.label), on: picture.fill.mode.id == m.id) { picture.pickFill(m.id) }
                        }
                    }
                    if picture.fill.mode.id == "zoom" {
                        HStack(spacing: 8) {
                            Text(tr("Zoom")).font(Typeface.small).foregroundStyle(.white.opacity(0.7))
                            Spacer()
                            IconChip(icon: "minus", label: tr("Zoom out")) { picture.zoom(-1) }
                            Text("\(picture.fill.percent)%").font(.system(size: 13, weight: .semibold).monospacedDigit()).frame(width: 58)
                            IconChip(icon: "plus", label: tr("Zoom in")) { picture.zoom(1) }
                        }
                    }
                }
                .padding(.horizontal, 8).padding(.bottom, 6)
            }
        }
    }
}

private struct DialRow: View {
    let picture: PictureModel
    let dial: PictureDials.Dial
    var body: some View {
        HStack(spacing: 10) {
            Text(tr(dial.label)).font(Typeface.small).foregroundStyle(.white.opacity(0.8)).frame(width: 82, alignment: .leading).lineLimit(1)
            Slider(value: Binding(get: { picture.dials[dial.id] }, set: { picture.turn(dial.id, to: snap($0)) }), in: dial.range)
                .controlSize(.small).tint(.white)
            Text(picture.dials.text(dial.id)).font(Typeface.small.monospacedDigit()).foregroundStyle(.white.opacity(0.7)).frame(width: 34, alignment: .trailing)
        }
    }

    private func snap(_ v: Double) -> Double {
        let s = (v / dial.step).rounded() * dial.step
        return abs(s) < dial.step / 2 ? 0 : (s * 100).rounded() / 100
    }
}

/// Anime4K, the installed shaders, or Smart picture where that is on (shader-menu.tsx, smart-picture-menu.tsx).
struct ShaderPanel: View {
    let model: PlayerModel
    private var picture: PictureModel { model.picture }

    var body: some View {
        let s = picture.shaders
        VStack(alignment: .leading, spacing: 0) {
            if s.smart {
                PanelHeader(title: tr("Smart picture"))
                PanelList {
                    PanelRow(title: tr("Auto"), detail: picture.fetching ? tr("Downloading…") : picture.plan?.summary, chosen: s.anime4kPick != "off") { picture.pick(anime4k: "auto") }
                    PanelRow(title: tr("Off"), chosen: s.anime4kPick == "off") { picture.pick(anime4k: "off") }
                }
                PanelNote(text: tr("Switch Smart picture off in Settings, Shaders to choose shaders yourself."))
            } else {
                PanelHeader(title: tr("Shaders"))
                if !s.installed.isEmpty { PanelList {
                    if s.anime4kReady(anime: picture.anime) {
                        caption(tr("Anime4K"))
                        PanelRow(title: tr("Auto"), detail: Anime4K.modes.first { $0.id == s.autoMode }.map { tr($0.label) }, chosen: s.anime4kPick == "auto") { picture.pick(anime4k: "auto") }
                        PanelRow(title: tr("Off"), chosen: s.anime4kPick == "off") { picture.pick(anime4k: "off") }
                        ForEach(Anime4K.modes) { m in
                            PanelRow(title: tr(m.label), detail: tr(m.about), chosen: s.anime4kPick == m.id) { picture.pick(anime4k: m.id) }
                        }
                    }
                    let have = ShaderPack.all.filter { s.installed[$0.id] != nil }
                    if !have.isEmpty {
                        caption(tr("Installed shaders"))
                        ForEach(have) { p in
                            let on = s.installed[p.id]?.on ?? false
                            PanelRow(title: p.name, chosen: on) { picture.turn(pack: p.id, on: !on) }
                        }
                    }
                } }
                if s.installed.isEmpty { PanelNote(text: tr("Install more shaders in Settings, Shaders to switch between them here.")) }
            }
        }
    }

    private func caption(_ t: String) -> some View {
        Text(t).font(Typeface.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.5))
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 2)
    }
}

/// Chips one after another, on as many lines as they need.
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        return CGSize(width: width, height: place(subviews, width).last.map { $0.maxY } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, place(subviews, bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func place(_ subviews: Subviews, _ width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        return subviews.map { v in
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += line + spacing; line = 0 }
            defer { x += s.width + spacing; line = max(line, s.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: s)
        }
    }
}
