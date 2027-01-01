import HarborKit
import SwiftUI

/// The corner of the window that speaks of updates: a small pill that waits, and the card it opens
/// into. The two are one surface that grows and shrinks.
struct UpdateSpot: View {
    /// A film is on: only a card already open stays.
    var quiet = false
    private let updater = Updater.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Face { case pill, card }
    private var face: Face? {
        if updater.open, updater.offered || updater.finished != nil || failing || updater.phase == .installing { return .card }
        return updater.waiting && !quiet ? .pill : nil
    }
    private var failing: Bool { if case .failed = updater.phase { true } else { false } }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let face {
                Group {
                    switch face {
                    case .pill: UpdatePill(updater: updater).transition(.opacity)
                    case .card: UpdateCard(updater: updater).transition(.opacity)
                    }
                }
                .background(Theme.surface)
                .clipShape(.rect(cornerRadius: 22, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.ink.opacity(0.1)) }
                .shadow(color: .black.opacity(0.45), radius: 28, y: 14)
                .padding(20)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 28)))
            }
        }
        .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: face)
        .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: kind)
        .onAppear { updater.start() }
        .task(id: updater.finished != nil && !updater.open) {
            // Said once, then it goes by itself.
            guard updater.finished != nil, !updater.open else { return }
            try? await Task.sleep(for: .seconds(12))
            if !Task.isCancelled { updater.dismissFinished() }
        }
    }

    private var kind: Int { updater.stage }
}

private extension Updater {
    /// Changes with what the card shows, not with every step of the download.
    var stage: Int {
        switch phase {
        case .downloading: 1
        case .checkingDownload: 2
        case .ready: 3
        case .installing: 4
        case .failed: 5
        default: 0
        }
    }
}

private struct UpdatePill: View {
    let updater: Updater

    var body: some View {
        HStack(spacing: 4) {
            Button { updater.open = true } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().stroke(Theme.accent.opacity(0.25), lineWidth: 2.5)
                        Circle().trim(from: 0, to: share).stroke(Theme.accent, style: .init(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
                        Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.accent)
                    }
                    .frame(width: 24, height: 24)
                    Text(label).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink)
                }
                .padding(.leading, 10).padding(.trailing, 6).frame(height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if case .downloading = updater.phase {} else {
                Button { updater.finished != nil ? updater.dismissFinished() : updater.later() } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                        .frame(width: 28, height: 28).contentShape(Circle())
                }
                .buttonStyle(UpdateControl(.icon))
                .accessibilityLabel(tr("common.close"))
            }
        }
        .padding(.trailing, 8)
        .fixedSize()
    }

    private var share: Double {
        switch updater.phase {
        case .downloading(let p): p.share
        case .checkingDownload, .ready, .installing: 1
        default: updater.finished != nil && !updater.offered ? 1 : 0
        }
    }

    private var label: String {
        switch updater.phase {
        case .downloading(let p): tr("Downloading {pct}%", ["pct": "\(Int((p.share * 100).rounded()))"])
        case .checkingDownload: tr("Downloading {pct}%", ["pct": "100"])
        case .ready: tr("Restart to update")
        case .installing: tr("update.installing")
        case .failed: tr("update.failed")
        case .available: tr("Update ready")
        default: tr("Up to date")
        }
    }

    private var symbol: String {
        switch updater.phase {
        case .ready, .installing: "arrow.clockwise"
        case .failed: "exclamationmark"
        case .available, .downloading, .checkingDownload: "arrow.up"
        default: "checkmark"
        }
    }
}

struct UpdateCard: View {
    let updater: Updater
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var done: Updater.Finished? { updater.offered || failure != nil || updater.phase == .installing ? nil : updater.finished }
    private var failure: UpdateFailure? { if case .failed(let why, _) = updater.phase { why } else { nil } }
    private var target: String { done?.version ?? updater.release?.version ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            sky
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(subtitle).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Theme.inkMuted)
                }
                words
                actions
            }
            .padding(18)
            .id(updater.stage)
            // One set of words goes before the next comes, on the same spot.
            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.22).delay(0.14)), removal: .opacity.animation(.easeOut(duration: 0.12))))
        }
        .frame(width: 372)
        .fixedSize()
    }

    // MARK: The sky, whose sun crosses with the download

    private var sun: Double {
        switch updater.phase {
        case .downloading(let p): 0.14 + p.share * 0.72
        case .checkingDownload, .ready, .installing: 0.86
        case .available, .failed: 0.14
        default: 0.86
        }
    }

    private var sky: some View {
        ZStack {
            LinearGradient(stops: [
                .init(color: Color(hex: 0x0F1832), location: 0), .init(color: Color(hex: 0x2C3563), location: 0.38), .init(color: Color(hex: 0x8A6482), location: 0.64),
                .init(color: Color(hex: 0xE0A878), location: 0.72), .init(color: Color(hex: 0xE6D6C6), location: 0.723), .init(color: Color(hex: 0xCDBFB6), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            GeometryReader { g in
                ForEach([(0.2, 0.24), (0.65, 0.14), (0.82, 0.36), (0.4, 0.44)], id: \.0) { x, y in
                    Circle().fill(.white.opacity(0.8)).frame(width: 1.5, height: 1.5).position(x: g.size.width * x, y: g.size.height * y)
                }
                Circle().fill(Color(hex: 0xFFE6BD)).frame(width: 22, height: 22)
                    .shadow(color: Color(hex: 0xFFC279, alpha: 0.6), radius: 16)
                    .position(x: g.size.width * sun, y: 95)
                    .animation(Motion.pick(.easeOut(duration: 0.5), reduce: reduceMotion), value: sun)
            }
            HStack {
                if let from = done.map(\.from) ?? updater.version, from != target { Text(from) }
                Spacer()
                Text(target)
            }
            .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Color(hex: 0x2A2336))
            .padding(.horizontal, 16).padding(.bottom, 8)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: 132)
        .overlay(alignment: .topTrailing) {
            if updater.phase != .installing {
                Button { done != nil ? updater.dismissFinished() : (updater.open = false) } label: {
                    Image(systemName: busy ? "chevron.down" : "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                        .frame(width: 32, height: 32).contentShape(Circle())
                }
                .buttonStyle(UpdateControl(.icon)).padding(10)
                .accessibilityLabel(tr(busy ? "chrome.minimize" : "common.close"))
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var busy: Bool {
        switch updater.phase {
        case .downloading, .checkingDownload: true
        default: false
        }
    }

    // MARK: Words

    private var title: String {
        if done != nil { return tr("Up to date") }
        return switch updater.phase {
        case .downloading, .checkingDownload: tr("update.downloading")
        case .ready: tr("update.ready")
        case .installing: tr("update.installing")
        case .failed(.install, _): tr("Finish updating Loaf")
        case .failed: tr("update.failed")
        default: tr("update.available")
        }
    }

    private var subtitle: String {
        var s = target.isEmpty ? tr("update.harborVersion", ["version": updater.version]) : tr("update.harborVersion", ["version": target])
        if updater.phase == .available, let size = updater.size { s += " · " + Self.mb(size) }
        return s
    }

    static func mb(_ bytes: Int64) -> String { "\(Int((Double(bytes) / 1_048_576).rounded())) MB" }

    @ViewBuilder private var words: some View {
        if done != nil || updater.phase == .available {
            let lines = UpdateRelease.lines(done.map(\.notes) ?? updater.release?.notes)
            if !lines.isEmpty {
                ViewThatFits(in: .vertical) {
                    notes(lines)
                    ScrollView { notes(lines) }
                }
                .frame(maxHeight: 168)
            }
        }
        switch updater.phase {
        case .downloading(let p):
            VStack(spacing: 4) {
                Text(p.total.map { tr("update.of", ["downloaded": Self.mb(p.received), "total": Self.mb($0)]) + " · \(Int((p.share * 100).rounded()))%" } ?? tr("update.fetching"))
                    .monospacedDigit().foregroundStyle(Theme.ink)
                Text(tr("update.keepUsing")).foregroundStyle(Theme.inkMuted)
            }
            .font(.system(size: 12.5)).frame(maxWidth: .infinity)
        case .checkingDownload:
            HStack(spacing: 10) { ProgressView().controlSize(.small); Text(tr("update.keepUsing")) }.font(.system(size: 12.5)).foregroundStyle(Theme.inkMuted)
        case .installing:
            HStack(spacing: 10) { ProgressView().controlSize(.small); Text(tr("update.restartAuto")) }.font(.system(size: 12.5)).foregroundStyle(Theme.inkMuted)
        case .failed(let why, let fetching):
            Text(Self.words(why, fetching: fetching, version: target)).font(.system(size: 12.5)).lineSpacing(3).foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        default: EmptyView()
        }
    }

    static func words(_ why: UpdateFailure, fetching: Bool, version: String) -> String {
        switch why {
        case .offline: tr(fetching ? "The update didn't download. Check your connection, then retry." : "update.errorServer")
        case .notGenuine: tr("The download is not a genuine Loaf release, so it was not installed.")
        case .place: tr("Loaf can't replace itself in this folder. Move it to Applications, or download the new version from GitHub.")
        case .system(let needs): tr("Loaf {version} needs macOS {system} or newer.", ["version": version, "system": needs])
        case .install: tr("Loaf {version} downloaded but did not install on its own.", ["version": version])
        }
    }

    private func notes(_ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Circle().fill(Theme.accent).frame(width: 6, height: 6).offset(y: -2)
                    Text(line).font(.system(size: 13)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Buttons

    @ViewBuilder private var actions: some View {
        if done != nil {
            row { main(tr("Done"), "checkmark") { updater.dismissFinished() } }
        } else {
            switch updater.phase {
            case .available:
                row {
                    quiet(tr("update.later")) { updater.later() }
                    main(updater.release?.archive == nil ? tr("Download from GitHub") : tr("update.download"), "arrow.down.to.line") { updater.fetch() }
                }
            case .ready:
                row {
                    quiet(tr("update.later")) { updater.later() }
                    main(tr("update.installRestart"), "arrow.clockwise") { updater.install() }
                }
            case .failed(.offline, _), .failed(.notGenuine, _):
                row {
                    quiet(tr("Download from GitHub")) { updater.openPage() }
                    main(tr("common.retry"), "arrow.clockwise") { Task { await updater.retry() } }
                }
            case .failed:
                row {
                    quiet(tr("common.close")) { updater.open = false }
                    main(tr("Download from GitHub"), "arrow.up.right") { updater.openPage() }
                }
            default: EmptyView()
            }
        }
    }

    private func row(@ViewBuilder _ buttons: () -> some View) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { buttons() }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .trailing, spacing: 8) { buttons() }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.top, 4)
    }

    private func main(_ label: String, _ symbol: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 12, weight: .bold)).accessibilityHidden(true)
                Text(label)
            }
        }
        .buttonStyle(UpdateControl(.primary))
    }

    private func quiet(_ label: String, _ act: @escaping () -> Void) -> some View {
        Button(label, action: act).buttonStyle(UpdateControl(.secondary))
    }
}

private struct UpdateControl: ButtonStyle {
    enum Kind { case primary, secondary, icon }
    let kind: Kind
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ kind: Kind) { self.kind = kind }

    func makeBody(configuration: Configuration) -> some View {
        let primary = kind == .primary
        let icon = kind == .icon
        let lit = hovered || configuration.isPressed
        let fill: Color = primary ? .white.opacity(lit ? 1 : 0.93)
            : icon ? .black.opacity(lit ? 0.54 : 0.28) : .white.opacity(lit ? 0.16 : 0.08)
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(primary ? Color.black : Color.white)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, icon ? 0 : 17)
            .frame(minHeight: icon ? nil : 36)
            .background(fill, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(primary ? 0 : lit ? 0.24 : 0.12)))
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.78 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: hovered)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .onHover { hovered = $0 }
    }
}

/// Settings ▸ Advanced ▸ About: which version this is, and a look for the next one.
struct UpdateLine: View {
    private let updater = Updater.shared

    var body: some View {
        if updater.follows {
            let ready = updater.offered
            SettingLine(id: "update", title: ready ? tr("Loaf {version} available", ["version": updater.release?.version ?? ""]) : tr("Check for updates"),
                        desc: status, press: press) {
                switch updater.phase {
                case .checking, .installing: ProgressView().controlSize(.small)
                default: Button(ready ? tr("Update now") : tr("Check for updates"), action: press).buttonStyle(SettingButtonStyle(main: ready))
                }
            }
        }
    }

    private func press() {
        if updater.offered { updater.open = true } else { Task { await updater.check(asked: true) } }
    }

    private var status: String {
        switch updater.phase {
        case .checking: tr("Checking GitHub for a newer build.")
        case .downloading(let p): tr("Downloading {pct}%", ["pct": "\(Int((p.share * 100).rounded()))"])
        case .checkingDownload: tr("Downloading {pct}%", ["pct": "100"])
        case .ready: tr("Downloaded. Ready to install and restart.")
        case .installing: tr("Installing. Loaf will restart.")
        case .available: tr("A new version is ready to download.")
        case .upToDate: tr("You're on the latest version.")
        case .failed(_, let fetching) where !fetching && updater.asked: tr("Couldn't reach the update server. Try again in a moment.")
        default: tr("Loaf checks automatically every few hours.")
        }
    }
}
