import HarborKit
import SwiftUI

/// The timer that pauses what plays, for the whole app: the player's own panel and the moon beside Downloads set the same one.
@MainActor
@Observable
final class SleepDesk {
    var timer = SleepTimer.off { didSet { if timer != oldValue { runOut() } } }
    @ObservationIgnored private var ending: Task<Void, Never>?

    /// With nothing playing it just ends; a film looks at it itself, and takes it off first.
    private func runOut() {
        ending?.cancel()
        guard let left = timer.left(Date()) else { return }
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(left + 2))
            guard !Task.isCancelled, let self, self.timer.due(Date()) else { return }
            self.timer = .off
        }
    }
}

/// The moon in the far corner (sleep-timer-button.tsx), where Settings › Playback › On screen has it.
struct SleepCorner: View {
    let model: AppModel
    @State private var open = false
    @Environment(\.windowWidth) private var windowWidth

    var body: some View {
        let desk = model.extras.sleep
        let on = model.flag("navbarSleepTimer") && !model.covered && !model.center.isOpen && windowWidth >= 700 && !(model.wide && model.pages.isEmpty)
        ZStack {
            if on {
                Button { open.toggle() } label: {
                    Image(systemName: desk.timer == .off ? "moon" : "moon.fill").contentTransition(.symbolEffect(.replace)).font(.system(size: 14, weight: .semibold))
                        .frame(width: Chrome.button, height: Chrome.button).contentShape(Circle()).glassEffect(.regular.interactive(), in: .circle)
                }
                .buttonStyle(.plain).foregroundStyle(Theme.ink)
                .help(tr("Sleep timer")).accessibilityLabel(tr("Sleep timer")).accessibilityValue(desk.timer.status(Date()) ?? tr("Off"))
                .panelPopover(isPresented: $open) { SleepPanel(desk: desk) }
                .transition(.opacity)
                .padding(.trailing, 8)
            }
        }
        .animation(Motion.quick, value: on)
        .animation(Motion.quick, value: desk.timer == .off)
        .onChange(of: on) { if !on { open = false } }
        .padding(.top, 12 + Chrome.shared.bar)
    }
}

private struct SleepPanel: View {
    let desk: SleepDesk
    @State private var count = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(tr("Sleep timer")).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                if desk.timer != .off {
                    Button(tr("Cancel")) { desk.timer = .off }.buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.danger).transition(.opacity)
                }
            }
            .frame(minHeight: 22)
            if desk.timer != .off {
                TimelineView(.periodic(from: .now, by: 1)) { t in
                    Text(desk.timer.status(t.date) ?? "").font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(Theme.ink)
                        .contentTransition(.numericText())
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 9).background(Theme.fill, in: .rect(cornerRadius: 10))
                }
                .padding(.top, 10).transition(.opacity)
            }
            heading(tr("Time"))
            HStack(spacing: 6) {
                ForEach([(30, trKey("30 min")), (60, trKey("1 hr")), (120, trKey("2 hr")), (180, trKey("3 hr"))], id: \.0) { m, name in
                    choice(tr(name), on: { if case .at(_, m) = desk.timer { true } else { false } }(), centred: true) { desk.timer = .at(Date().addingTimeInterval(Double(m) * 60), minutes: m) }
                }
            }
            heading(tr("Episodes"))
            VStack(spacing: 6) {
                choice(tr("After the one playing ends"), on: desk.timer == .episodes(1)) { desk.timer = .episodes(1) }
                HStack(spacing: 6) {
                    choice(tr("After {n} episodes", ["n": count]), on: { if case .episodes(let n) = desk.timer { n > 1 } else { false } }()) { desk.timer = .episodes(count) }
                    HStack(spacing: 0) {
                        step("minus", tr("Fewer episodes"), count > 1) { count -= 1 }
                        step("plus", tr("More episodes"), count < 9) { count += 1 }
                    }
                    .background(Theme.fill, in: .rect(cornerRadius: 9))
                }
            }
            Text(tr("Playback pauses when the timer runs out. Works for movies too: one movie counts as one episode."))
                .font(Typeface.small).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
        }
        .padding(16)
        .frame(width: 320)
        .animation(Motion.quick, value: desk.timer)
    }

    private func heading(_ t: String) -> some View {
        Text(t).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkMuted).padding(.top, 14).padding(.bottom, 7)
    }

    private func choice(_ t: String, on: Bool, centred: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(t).font(.system(size: 13, weight: on ? .semibold : .medium)).foregroundStyle(on ? Theme.canvas : Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
                .contentTransition(.numericText())
                .padding(.horizontal, centred ? 4 : 12).frame(maxWidth: .infinity, minHeight: 34, alignment: centred ? .center : .leading)
                .background(on ? AnyShapeStyle(Theme.ink) : AnyShapeStyle(Theme.fill), in: .rect(cornerRadius: 9)).contentShape(.rect(cornerRadius: 9))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func step(_ symbol: String, _ label: String, _ can: Bool, _ act: @escaping () -> Void) -> some View {
        Button { withAnimation(Motion.quick, act) } label: { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).frame(width: 32, height: 34).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(Theme.ink).disabled(!can).opacity(can ? 1 : 0.35).help(label).accessibilityLabel(label)
    }
}
