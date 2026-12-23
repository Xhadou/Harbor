import AppKit
import HarborKit
import HarborPlayer
import SwiftUI

/// Several channels at once: tiles that can be sized against each other, one of them heard.
struct MultiviewPage: View {
    let model: AppModel
    let desk: MultiDesk
    let active: Bool
    var focused: FocusState<Bool>.Binding
    let escape: () -> Void
    @State private var cursor: Int?
    @State private var full = false
    /// Full screen was asked for here, so leaving ends it.
    @State private var wentFull = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var bare: Bool { desk.bare || full }
    private struct Slot: Identifiable { let id: Int }

    var body: some View {
        VStack(spacing: 0) {
            bar
            if !bare, !desk.noticeGone { notice }
            TileBoard(model: model, desk: desk, cursor: $cursor)
                .padding(.horizontal, bare ? 12 : Theme.pageInset)
                .padding(.bottom, bare ? 12 : 28)
        }
        .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: bare)
        .animation(Motion.quick, value: desk.noticeGone)
        .holdsKeys(focused, when: active && desk.picking == nil && !model.center.isOpen, model: model)
        .onSideKeys { step($0, 0); return .handled }
        .onKeyPress(.upArrow) { step(0, -1); return .handled }
        .onKeyPress(.downArrow) { step(0, 1); return .handled }
        .onKeyPress(.return) { press(); return .handled }
        .onKeyPress(.space) { press(); return .handled }
        .onKeyPress("c") { if let cursor { desk.picking = cursor }; return .handled }
        .onKeyPress("f") { fullScreen(); return .handled }
        .onDeleteCommand { if let cursor { withAnimation(Motion.quick) { desk.close(cursor) } } }
        .onKeyPress(.escape) {
            if full { fullScreen() } else if desk.bare { desk.bare = false } else { escape() }
            return .handled
        }
        .onChange(of: bare) { _, on in model.wide = on }
        // The player has the connection and the sound to itself.
        .onChange(of: model.playback != nil) { _, on in if on { desk.clear() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { _ in full = true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in full = false }
        .onAppear { full = PlayerModel.isFullScreen }
        .onDisappear {
            desk.leave()
            model.wide = false
            if wentFull, PlayerModel.isFullScreen { PlayerModel.window?.toggleFullScreen(nil) }
        }
        .sheet(item: Binding { desk.picking.map(Slot.init) } set: { desk.picking = $0?.id }) { slot in
            TilePicker(desk: desk, slot: slot.id) { ch in
                desk.picking = nil
                if let ch { withAnimation(Motion.quick) { desk.put(ch, in: slot.id) } }
            }
            .panelHost()
        }
    }

    private func step(_ dx: Int, _ dy: Int) {
        guard let c = cursor, c < desk.plan.layout.count else { cursor = max(0, min(desk.sound, desk.plan.layout.count - 1)); return }
        if let n = desk.plan.next(from: c, dx: dx, dy: dy) { cursor = n }
    }

    private func press() {
        guard let c = cursor else { cursor = 0; return }
        if desk.slots[c] == nil { desk.picking = c } else { desk.hear(desk.sound == c ? nil : c) }
    }

    private func fullScreen() {
        wentFull = !PlayerModel.isFullScreen
        PlayerModel.window?.toggleFullScreen(nil)
    }

    // MARK: Over the tiles

    private var bar: some View {
        HStack(spacing: 8) {
            if !bare {
                ForEach(MultiviewLayout.allCases, id: \.self) { l in
                    Button { withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { desk.plan.layout = l }; desk.save() } label: { Image(systemName: l.symbol).font(.system(size: 14, weight: .medium)) }
                        .buttonStyle(PillButton(on: desk.plan.layout == l, large: true)).help(l.title).accessibilityLabel(l.title)
                        .accessibilityAddTraits(desk.plan.layout == l ? .isSelected : [])
                }
                if desk.filled > 0 { Button(tr("Clear all")) { withAnimation(Motion.quick) { desk.clear() } }.buttonStyle(PillButton(large: true)).padding(.leading, 8).transition(.opacity) }
                Spacer(minLength: 12)
                Text(tr("Pick channels into the grid below. Audio follows the highlighted tile.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(1)
                Button(action: fullScreen) { Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 12, weight: .semibold)) }
                    .buttonStyle(PillButton(large: true)).help(tr("Fullscreen split view")).accessibilityLabel(tr("Fullscreen split view"))
                Button { desk.bare = true } label: { Image(systemName: "chevron.up").font(.system(size: 12, weight: .semibold)) }
                    .buttonStyle(PillButton(large: true)).help(tr("Hide controls, full grid")).accessibilityLabel(tr("Hide controls"))
            } else {
                Spacer()
                Button { if full { fullScreen() } else { desk.bare = false } } label: { Image(systemName: full ? "arrow.down.right.and.arrow.up.left" : "chevron.down").font(.system(size: 11, weight: .semibold)) }
                    .buttonStyle(PillButton()).help(full ? tr("Exit fullscreen") : tr("Show controls")).accessibilityLabel(full ? tr("Exit fullscreen") : tr("Show controls"))
            }
        }
        .animation(Motion.quick, value: desk.filled > 0)
        .padding(.horizontal, bare ? 12 : Theme.pageInset)
        .padding(.top, bare ? 11 : 0).padding(.bottom, bare ? 8 : 14)
    }

    private var notice: some View {
        HStack(spacing: 12) {
            Image(systemName: "info.circle").foregroundStyle(Theme.inkSubtle)
            Text(tr("Most IPTV providers cap simultaneous streams per account (commonly 1–2). If a tile drops to \"Stream offline\" while others play, your provider may be throttling. Try closing a stream and retrying."))
                .foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button { desk.noticeGone = true } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }.buttonStyle(PillButton()).accessibilityLabel(tr("Dismiss"))
        }
        .font(Typeface.small)
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 9)
        .background(Theme.fillWell, in: .rect(cornerRadius: Theme.cardRadius))
        .padding(.horizontal, Theme.pageInset).padding(.bottom, 14)
        .transition(.opacity)
    }
}

extension MultiviewLayout {
    var symbol: String {
        switch self {
        case .one: "rectangle"
        case .side: "rectangle.split.2x1"
        case .stacked: "rectangle.split.1x2"
        case .three: "rectangle.split.3x1"
        case .four: "rectangle.split.2x2"
        }
    }
    var title: String {
        switch self {
        case .one: tr("Single")
        case .side: tr("Side by side")
        case .stacked: tr("Stacked")
        case .three: tr("Triple")
        case .four: tr("Quad")
        }
    }
}

// MARK: Tiles

/// The tiles and the lines between them, which are dragged.
private struct TileBoard: View {
    let model: AppModel
    let desk: MultiDesk
    @Binding var cursor: Int?
    @State private var over: Int?
    /// The lines as they were when a drag began.
    @State private var before: MultiviewPlan?
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        GeometryReader { g in
            let f = desk.plan.frames(in: g.size)
            BoardLayout(frames: f.tiles + f.lines.map(\.frame) + (f.corner.map { [CGRect(x: $0.x - 14, y: $0.y - 14, width: 28, height: 28)] } ?? [])) {
                ForEach(f.tiles.indices, id: \.self) { i in
                    TileView(desk: desk, index: i, tile: desk.slots[i], heard: desk.sound == i, lit: over == i || cursor == i, pointed: cursor == i) { cursor = nil }
                        .onHover { over = $0 ? i : over == i ? nil : over }
                        .transition(.opacity)
                }
                ForEach(f.lines, id: \.line) { l in
                    LineHandle(line: l.line) { d, done in drag([l.line], by: d, whole: CGSize(width: l.whole, height: l.whole), done: done) } nudge: { nudge(l.line, $0) }
                }
                if f.corner != nil {
                    CornerHandle { d, done in drag([.split, .row, .row2], by: d, whole: g.size, done: done) } align: {
                        withAnimation(Motion.quick) { desk.plan.alignRows() }
                        desk.save()
                    }
                }
            }
        }
    }

    private func drag(_ lines: [MultiviewPlan.Line], by d: CGSize, whole: CGSize, done: Bool) {
        let was = before ?? desk.plan
        if before == nil { before = was }
        var next = desk.plan
        for l in lines {
            let way = l.isUpright ? (direction == .rightToLeft ? -d.width : d.width) / max(1, whole.width) : d.height / max(1, whole.height)
            next[l] = was[l] + Double(way) * 100
        }
        desk.plan = next
        if done { before = nil; desk.save() }
    }

    private func nudge(_ l: MultiviewPlan.Line, _ step: Double) {
        withAnimation(Motion.quick) { desk.plan[l] += step * 2.5 }
        desk.save()
    }
}

/// Puts each view where it was worked out to be, mirrored where the language runs from the right.
private struct BoardLayout: Layout {
    let frames: [CGRect]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, f) in zip(subviews, frames) { v.place(at: CGPoint(x: b.minX + f.minX, y: b.minY + f.minY), proposal: ProposedViewSize(f.size)) }
    }
}

private struct TileView: View {
    let desk: MultiDesk
    let index: Int
    let tile: MultiTile?
    let heard: Bool
    let lit: Bool
    /// The keys are here.
    let pointed: Bool
    let clicked: () -> Void

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.cardRadius).fill(tile == nil ? lit ? Theme.raised : Theme.surface : .black)
            if let tile { playing(tile).id(tile.id).transition(.opacity) } else { empty.transition(.opacity) }
        }
        .clipShape(.rect(cornerRadius: Theme.cardRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardRadius)
                .strokeBorder(.white.opacity(pointed ? 0.9 : heard && tile != nil && desk.plan.layout != .one ? 0.45 : 0), lineWidth: pointed ? 2.5 : 1.5)
                .allowsHitTesting(false)
        }
        .animation(Motion.quick, value: lit)
        .animation(Motion.quick, value: pointed)
        .animation(Motion.quick, value: heard)
        .panelMenu { if let tile { menu(tile) } }
    }

    private var empty: some View {
        Button { clicked(); desk.picking = index } label: {
            VStack(spacing: 12) {
                Image(systemName: "plus").font(.system(size: 20, weight: .medium)).foregroundStyle(lit ? Theme.ink : Theme.inkMuted)
                    .frame(width: 52, height: 52).background(lit ? Theme.fillHover : Theme.fill, in: .circle)
                Text(tr("Add a channel")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func playing(_ t: MultiTile) -> some View {
        ZStack {
            if let p = t.player { PlayerVideoView(player: p).opacity(t.state == .playing ? 1 : 0.35) }
            Color.clear.contentShape(Rectangle()).onTapGesture { clicked(); desk.hear(index) }
            switch t.state {
            case .playing: EmptyView()
            case .loading: ProgressView().controlSize(.regular).tint(.white)
            case .retrying:
                VStack(spacing: 10) { ProgressView().controlSize(.regular).tint(.white); Text(tr("Reconnecting…")).font(Typeface.small).foregroundStyle(Theme.inkMuted) }
            case .offline:
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 22, weight: .light)).foregroundStyle(Theme.inkSubtle)
                    Text(tr("Stream offline")).font(Typeface.body).fontWeight(.medium).foregroundStyle(Theme.ink)
                    Text(tr("If multiple streams are running, your IPTV provider may limit concurrent connections.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).multilineTextAlignment(.center).frame(maxWidth: 280)
                    Button(tr("Retry")) { desk.retry(index) }.buttonStyle(PillButton()).padding(.top, 4)
                }
                .padding(16)
            }
            VStack { head(t); Spacer(minLength: 0) }
        }
        .animation(Motion.quick, value: t.state)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(t.channel.name)
    }

    private func head(_ t: MultiTile) -> some View {
        HStack(spacing: 6) {
            Image(systemName: heard ? "speaker.wave.2.fill" : "speaker.slash.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(heard ? .white : .white.opacity(0.5)).frame(width: 18)
            Text(verbatim: t.channel.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1).shadow(color: .black.opacity(0.6), radius: 3)
            Spacer(minLength: 8)
            if lit {
                HStack(spacing: 6) {
                    button("arrow.triangle.2.circlepath", tr("Change channel")) { desk.picking = index }
                    button(heard ? "speaker.slash" : "speaker.wave.2", heard ? tr("Mute") : tr("Unmute this cell")) { desk.hear(heard ? nil : index) }
                    button("xmark", tr("Close cell")) { withAnimation(Motion.quick) { desk.close(index) } }
                }
                .transition(.opacity)
            }
        }
        .padding(.leading, 12).padding(.trailing, 8).frame(height: 46)
        .background(LinearGradient(colors: [.black.opacity(0.65), .clear], startPoint: .top, endPoint: .bottom).allowsHitTesting(false))
    }

    private func button(_ symbol: String, _ label: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 28, height: 28).background(.black.opacity(0.55), in: .circle).contentShape(Circle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }

    @ViewBuilder private func menu(_ t: MultiTile) -> some View {
        Button(tr("Play"), systemImage: "play") { desk.live.play(t.channel) }
        Button(tr("Change channel"), systemImage: "arrow.triangle.2.circlepath") { desk.picking = index }
        Button(heard ? tr("Mute") : tr("Unmute this cell"), systemImage: heard ? "speaker.slash" : "speaker.wave.2") { desk.hear(heard ? nil : index) }
        PanelRule()
        Button(tr("Close cell"), systemImage: "xmark") { withAnimation(Motion.quick) { desk.close(index) } }
    }
}

/// A line between two tiles: dragged, or moved with the arrow keys once it is tabbed to.
private struct LineHandle: View {
    let line: MultiviewPlan.Line
    let drag: (CGSize, Bool) -> Void
    let nudge: (Double) -> Void
    @State private var over = false
    @FocusState private var focused: Bool

    var body: some View {
        let up = line.isUpright, on = over || focused
        ZStack {
            Color.clear.contentShape(Rectangle())
            Capsule().fill(.white.opacity(on ? 0.7 : 0.14)).frame(width: up ? 3 : 44, height: up ? 44 : 3)
        }
        .onHover { over = $0 }
        .pointerStyle(up ? .columnResize : .rowResize)
        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { drag($0.translation, false) }.onEnded { drag($0.translation, true) })
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onSideKeys { nudge(Double($0)); return .handled }
        .onKeyPress(.upArrow) { nudge(-1); return .handled }
        .onKeyPress(.downArrow) { nudge(1); return .handled }
        .animation(Motion.quick, value: on)
        .help(up ? tr("Drag or use arrow keys to resize columns") : tr("Drag or use arrow keys to resize rows"))
        .accessibilityElement()
        .accessibilityLabel(up ? tr("Resize columns") : tr("Resize rows"))
        .accessibilityAdjustableAction { nudge($0 == .increment ? 1 : -1) }
    }
}

/// Where four tiles meet: all of them at once.
private struct CornerHandle: View {
    let drag: (CGSize, Bool) -> Void
    let align: () -> Void
    @State private var over = false

    var body: some View {
        Circle().fill(.white.opacity(over ? 0.9 : 0)).frame(width: 12, height: 12)
            .frame(width: 28, height: 28).contentShape(Circle())
            .onHover { over = $0 }
            .pointerStyle(.grabIdle)
            .onTapGesture(count: 2, perform: align)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { drag($0.translation, false) }.onEnded { drag($0.translation, true) })
            .animation(Motion.quick, value: over)
            .help(tr("Drag to resize all four panels · Double-click to align rows"))
            .accessibilityHidden(true)
    }
}
