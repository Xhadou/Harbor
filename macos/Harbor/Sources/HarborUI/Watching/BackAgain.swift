import AppKit
import HarborKit
import SwiftUI

// What changed while Harbor wasn't looked at turns up by itself (home.tsx:405-431, 640-697).

extension AppModel {
    /// Harbor is in front again, or the connection is back.
    func cameBack() async {
        guard let p = active, phase == .main else { return }
        watching.send()
        if home.isEmpty || home.rows.isEmpty && !p.kid {
            if !homeLoading, watching.online { refreshHome() }
            return
        }
        // The account's own documents, as often as the released app asks for them.
        if harbor.signedIn, privateWatching ? nowMs() - accountRead > 60_000 : nowMs() - accountRead > 5 * 60_000 { try? await pullAccount() }
        await readLibraryAgain()
    }

    func cameOnline() { Task { await cameBack() } }

    /// The library as Stremio has it now; the page moves only where something changed.
    func readLibraryAgain() async {
        guard let p = active, playback == nil, !homeLoading else { return }
        let key = activeKey, before = library, places = watching.places
        await progressSaved()
        if let key {
            guard let read = try? await stremio.library(key), active?.syncId == p.syncId, activeKey == key, playback == nil else { return }
            takeLibrary(read, p)
        } else {
            takeLibrary(await vault.titles(p.syncId).map(\.item), p)
        }
        await readMarks(p)
        await watching.read()
        guard library != before || watching.places != places || privateWatching else { return }
        let items = await gatherContinue(p)
        guard active?.syncId == p.syncId, playback == nil else { return }
        var next = home
        next.continueWatching = p.kid ? items : browse?.named(items) ?? items
        if !p.kid { next.saved = savedTitles() }
        guard next != home else { return }
        withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { home = next }
        next.keep(p.syncId)
    }

    func savedTitles() -> [TitleRef] {
        var seen = Set<String>()
        return library.filter { seen.insert($0.id).inserted }.filter { !$0.removed && !$0.temp }.sorted { $0.mtimeMs > $1.mtimeMs }.map(TitleRef.init)
    }
}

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
                guard front, (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
                await model.cameBack()
            }
            .task(id: homeShows) {
                guard homeShows else { return }
                if model.home.isEmpty { await model.cameBack() }
                while (try? await Task.sleep(for: .seconds(30))) != nil {
                    // A profile without Stremio has nothing there to ask.
                    if model.activeKey != nil, !model.privateWatching, model.watching.online { await model.readLibraryAgain() }
                }
            }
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
