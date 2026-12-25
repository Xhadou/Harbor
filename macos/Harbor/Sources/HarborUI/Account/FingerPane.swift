import AppKit
import LocalAuthentication
import LocalAuthenticationEmbeddedUI
import SwiftUI
import HarborKit

/// Touch ID on the PIN's own page: the system's mark stands there and waits for a finger, with no box over the window.
struct FingerPane: View {
    let model: AppModel
    let profile: Profile
    let name: String
    let opened: () -> Void
    /// It asked for nothing any more: too many wrong ones, or the lid went down.
    let ended: () -> Void
    /// The system's mark has this size of its own.
    private static let size: CGFloat = 64
    @State private var face: LAContext?
    @State private var round = 0

    var body: some View {
        ZStack {
            if let face { FingerMark(face: face).id(ObjectIdentifier(face)).transition(.opacity) } else {
                Button(action: again) { Image(systemName: "touchid").font(.system(size: 50, weight: .light)).foregroundStyle(Theme.inkMuted).frame(width: Self.size, height: Self.size).contentShape(.circle) }
                    .buttonStyle(.plain).transition(.opacity)
            }
        }
        .frame(width: Self.size, height: Self.size)
        .accessibilityLabel(tr("Use {face}", ["face": name]))
        .animation(Motion.quick, value: face == nil)
        .task(id: round) { await wait() }
        // The system stops asking when another app comes to the front.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in if face == nil { again() } }
    }

    private func again() { round += 1 }

    private func wait() async {
        // Another thread only ever calls it off.
        nonisolated(unsafe) let c = LAContext()
        face = c
        // The mark has to stand in the window before it is asked.
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        let right = await withTaskCancellationHandler { await FaceDoor.shared.opens(model, profile, with: c) } onCancel: { c.invalidate() }
        guard !Task.isCancelled else { return }
        if right { return opened() }
        face = nil
        if !FaceDoor.ready || !FaceDoor.shared.isOn(model, profile) { ended() }
    }
}

private struct FingerMark: NSViewRepresentable {
    let face: LAContext
    func makeNSView(context: Context) -> LAAuthenticationView { LAAuthenticationView(context: face, controlSize: .regular) }
    func updateNSView(_ view: LAAuthenticationView, context: Context) {}
}

/// Asked once a PIN is set, on a Mac that knows a finger.
struct FingerOffer: View {
    let profile: Profile
    let kind: (name: String, symbol: String)
    let use: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            Image(systemName: kind.symbol).font(.system(size: 44, weight: .light)).foregroundStyle(Theme.ink).accessibilityHidden(true)
            VStack(spacing: 8) {
                Text(tr("Open {name} with {face}?", ["name": profile.name, "face": kind.name])).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(tr("Anyone with a fingerprint on this Mac could open the profile too.")).font(Typeface.lead).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button(tr("Not now"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(tr("Use {face}", ["face": kind.name]), action: use).buttonStyle(.settingMain).keyboardShortcut(.defaultAction)
            }
        }
    }
}
