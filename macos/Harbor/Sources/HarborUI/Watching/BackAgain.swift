import AppKit
import HarborKit
import SwiftUI

// What changed while Harbor wasn't looked at turns up by itself (home.tsx:405-431, 640-697).

/// Reads again as Harbor comes to the front, and every half minute while Home is what is seen.
struct ComesBack: ViewModifier {
    let model: AppModel
    @State private var front = NSApplication.shared.isActive

    private var homeShows: Bool { model.phase == .main && model.place == (model.active?.kid == true ? .kids : .home) && model.pages.isEmpty && !model.covered && front }

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in front = true }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in front = false }
            // One coming to the front, however many notices of it there are.
            .task(id: front) {
                guard front else { return }
                _ = await ComingBack().opened { await model.cameBack() }
            }
            .task(id: homeShows) {
                guard homeShows else { return }
                if model.home.isEmpty { await model.cameBack() }
                await ComingBack().whileHomeShows { await model.homeTurn(beside: true) }
            }
            .onChange(of: model.watchedFilms) { _, all in model.browse?.watchedElsewhere(all) }
    }
}

/// Home gone down: no row comes, goes or changes by itself over what is seen, until it is at its top again.
struct HomeStays: ViewModifier {
    let model: AppModel
    @State private var isDown = false

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 40 } action: { _, down in isDown = down; stays(down) }
            .onAppear { if isDown { stays(true) } }
            .onDisappear { stays(false) }
    }

    private func stays(_ down: Bool) {
        model.keepsStill = down ? { $0 ? .inPlace : .free } : nil
        if !down { model.settleHome() }
    }
}

/// "You're offline" at the top of the window, with the way to what still plays (offline-banner.tsx).
struct OfflineBar: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Opened without a connection, Harbor starts where something plays; once.
    @State private var routed = false
    private var isIn: Bool { model.phase == .main && !model.settingUp }

    private var saved: Bool { model.places.contains(.downloads) && model.extras.downloads.items.contains { $0.status == .done } }
    private var shows: Bool { !model.watching.online && model.phase == .main && !model.covered && !model.settingUp }

    var body: some View {
        ZStack {
            if shows {
                HStack(spacing: 10) {
                    Image(systemName: "wifi.slash").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkSubtle)
                    Text(saved ? tr("You're offline. Your downloads still play.") : tr("You're offline")).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    if saved, model.place != .downloads || !model.pages.isEmpty {
                        Button(tr("nav.downloads")) { model.goTo(.downloads) }
                            .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.canvas)
                            .padding(.horizontal, 12).frame(height: 26).background(Theme.ink, in: .capsule).contentShape(.capsule)
                    }
                }
                .padding(.leading, 16).padding(.trailing, saved ? 8 : 16).frame(height: 40)
                .background(Theme.elevated.opacity(0.95), in: .capsule).shadow(color: .black.opacity(0.45), radius: 14, y: 8)
                .padding(.horizontal, 16)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -28)))
            }
        }
        .padding(.top, 64)
        .animation(Motion.pick(Motion.screen, reduce: reduceMotion), value: shows)
        .animation(Motion.quick, value: saved)
        .onChange(of: isIn, initial: true) { _, on in
            guard on, !routed else { return }
            routed = true
            if !model.watching.online, saved, model.pages.isEmpty { model.place = .downloads }
        }
    }
}
