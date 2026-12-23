import HarborKit
import QuartzCore
import SwiftUI

/// The downloads in the window's corner, on every page while there are any (downloads-popover.tsx):
/// it turns while one is on its way, and its list does what the Downloads page can.
struct DownloadsCorner: View {
    let model: AppModel
    @State private var open = false
    @Environment(\.windowWidth) private var windowWidth

    var body: some View {
        let center = model.extras.downloads, party = PartyButton.shown(model.extras.party)
        // Not for children: what is saved here is everyone's.
        let on = model.canDownload && !model.covered && !model.center.isOpen && windowWidth >= 900 && !(model.wide && model.pages.isEmpty)
            && center.items.contains(where: DownloadFilter.all.matches)
        ZStack {
            if on {
                Button { open.toggle() } label: { DownloadsSign(turning: center.items.contains { $0.status == .downloading }, count: center.activeCount) }
                    .buttonStyle(.plain).foregroundStyle(Theme.ink)
                    .help(tr("Downloads"))
                    .accessibilityLabel(center.activeCount > 0 ? "\(tr("Downloads")), \(center.activeCount)" : tr("Downloads"))
                    .panelPopover(isPresented: $open) { DownloadsList(model: model, center: center) { open = false } }
                    .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: on)
        .onChange(of: on) { if !on { open = false } }
        .padding(.top, 12 + Chrome.shared.bar)
        .padding(.trailing, party ? 8 : 0)
    }
}

private struct DownloadsSign: View {
    let turning: Bool
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "arrow.down").font(.system(size: 14, weight: .semibold))
            .frame(width: Chrome.button, height: Chrome.button)
            .overlay { if turning { TurningArc(still: reduceMotion).padding(5).transition(.opacity) } }
            .contentShape(Circle())
            .glassEffect(.regular.interactive(), in: .circle)
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    Text("\(count)").font(.system(size: 9.5, weight: .bold)).monospacedDigit().foregroundStyle(Theme.canvas).contentTransition(.numericText())
                        .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16).background(Theme.ink, in: .capsule)
                        .offset(x: 4, y: -4).transition(.scale.combined(with: .opacity))
                }
            }
            .animation(Motion.quick, value: turning)
            .animation(Motion.quick, value: count)
    }
}

/// Turned by the window server: the app itself draws nothing for it.
private struct TurningArc: NSViewRepresentable {
    let still: Bool

    func makeNSView(context: Context) -> Arc { Arc() }
    func updateNSView(_ v: Arc, context: Context) { v.turn(!still) }

    final class Arc: NSView {
        private let arc = CAShapeLayer()
        private var turning = false

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            arc.fillColor = nil
            arc.strokeColor = NSColor.white.cgColor
            arc.lineWidth = 2
            arc.lineCap = .round
            arc.strokeEnd = 0.3
            layer?.addSublayer(arc)
        }

        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            arc.bounds = bounds
            arc.position = CGPoint(x: bounds.midX, y: bounds.midY)
            arc.path = CGPath(ellipseIn: bounds.insetBy(dx: 1, dy: 1), transform: nil)
            CATransaction.commit()
        }

        func turn(_ on: Bool) { turning = on; go() }
        /// Out of the window its animations are dropped.
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); go() }

        private func go() {
            guard turning, window != nil else { return arc.removeAnimation(forKey: "turn") }
            guard arc.animation(forKey: "turn") == nil else { return }
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.byValue = -2 * Double.pi
            a.duration = 1.1
            a.repeatCount = .infinity
            arc.add(a, forKey: "turn")
        }
    }
}

private struct DownloadsList: View {
    let model: AppModel
    let center: DownloadCenter
    let close: () -> Void

    var body: some View {
        let shown = Array(center.items.filter(DownloadFilter.all.matches).prefix(8))
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(tr("Downloads")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                Button(tr("See all")) { close(); model.nextFrame { [model] in model.backToPlace(.downloads) } }.buttonStyle(.plain).font(.system(size: 12.5)).foregroundStyle(Theme.inkMuted)
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(shown) { d in DownloadsListRow(model: model, center: center, item: d, close: close).transition(.opacity) }
                }
                .padding(.horizontal, 8).padding(.bottom, 10)
                .animation(Motion.quick, value: shown.map(\.id))
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 420)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 360)
    }
}

private struct DownloadsListRow: View {
    let model: AppModel
    let center: DownloadCenter
    let item: DownloadItem
    let close: () -> Void
    @State private var over = false

    var body: some View {
        HStack(spacing: 8) {
            Button {
                close()
                model.nextFrame { [model, item] in model.open(TitleRef(item)) }
            } label: { words.contentShape(Rectangle()) }
                .buttonStyle(.plain).help(tr("Go to show"))
            buttons
        }
        .padding(8)
        .background(Theme.ink.opacity(over ? 0.06 : 0), in: .rect(cornerRadius: 10))
        .contentShape(Rectangle())
        .onHover { over = $0 }
        .animation(Motion.quick, value: over)
        .animation(Motion.quick, value: item.status)
        .opacity(center.removing.contains(item.id) ? 0.45 : 1)
        .panelMenu { DownloadActions(model: model, center: center, item: item) }
    }

    private var words: some View {
        HStack(spacing: 11) {
            RemoteImage(item.poster, width: 34, height: 51).frame(width: 34, height: 51).background(Theme.raised).clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                if let s = item.season, let e = item.episode {
                    Text([tr("S{s} E{e}", ["s": s, "e": e]), item.episodeName].compactMap(\.self).joined(separator: " · ")).font(.system(size: 11.5)).foregroundStyle(Theme.inkMuted).lineLimit(1)
                }
                if item.active {
                    HStack(spacing: 8) {
                        GeometryReader { g in
                            Capsule().fill(Theme.fill)
                            Capsule().fill(item.status == .paused ? Theme.inkMuted : Theme.accent).frame(width: g.size.width * max(0.02, item.ratio)).animation(.easeOut(duration: 0.4), value: item.ratio)
                        }
                        .frame(height: 4)
                        Text(progress).font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.inkMuted).fixedSize()
                    }
                } else {
                    Text(state).font(.system(size: 11.5)).foregroundStyle(item.status == .error ? Theme.danger : Theme.inkMuted).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var progress: String {
        if item.status == .paused { return tr("Paused") }
        let share = "\(Int((item.ratio * 100).rounded()))%"
        return DownloadText.leftInFull(item, speed: center.speeds[item.id] ?? 0, up: true).map { "\(share) · \($0)" } ?? share
    }

    private var state: String {
        switch item.status {
        case .done: tr("Completed")
        case .error: item.error ?? tr("Failed")
        case .interrupted: tr("Interrupted")
        default: tr("Canceled")
        }
    }

    private var buttons: some View {
        let can = center.can(item)
        return HStack(spacing: 0) {
            if item.active {
                button(can.resume ? "play.fill" : "pause.fill", can.resume ? tr("Resume") : tr("Pause")) { can.resume ? center.resume(item.id) : center.pause(item.id) }
                button("xmark", tr("Cancel")) { center.cancel(item.id) }
            } else {
                if can.play {
                    button("play.fill", tr("Play")) { close(); center.play(item) }
                    button("folder", tr("Show in folder")) { center.reveal(item) }
                }
                button("trash", tr("Delete file")) { close(); center.askDelete(item) }
            }
            PanelMenu { DownloadActions(model: model, center: center, item: item) } label: {
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).frame(width: 28, height: 28).contentShape(Circle())
            }
            .buttonStyle(.plain).foregroundStyle(Theme.inkMuted).fixedSize().help(tr("More actions")).accessibilityLabel(tr("More actions"))
        }
        .disabled(center.removing.contains(item.id))
    }

    private func button(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 12.5, weight: .medium)).contentTransition(.symbolEffect(.replace)) }
            .buttonStyle(BarButton(size: 28)).foregroundStyle(Theme.inkMuted).help(label).accessibilityLabel(label)
    }
}
