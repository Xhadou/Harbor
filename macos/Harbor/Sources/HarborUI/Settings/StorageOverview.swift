import HarborKit
import SwiftUI

/// Settings › Storage › Overview (storage-panel.tsx): how much room Harbor takes of what this Mac has
/// for it, and what takes it, the largest first.
struct StorageOverviewPart: View {
    let model: AppModel
    @State private var use: Use?

    struct Use: Equatable, Sendable {
        var parts: [Part: Int] = [:]
        /// What is free on the disk Harbor keeps its data on.
        var free = 0
        /// Films are counted by themselves, as in the released app.
        var own: Int { parts.filter { $0.key != .streams && $0.key != .downloads }.values.reduce(0, +) }
        var share: Double { own + free > 0 ? min(1, Double(own) / Double(own + free)) : 0 }
    }

    enum Part: CaseIterable, Sendable { case pictures, pages, live, streams, downloads, settings, temporary }

    var body: some View {
        SettingLines {
            SettingLine(id: "storage.used", title: tr("Space in use"),
                        desc: use.map { tr("{used} used within a {quota} storage allowance. Video downloads and other files on disk are not included.", ["used": bytes($0.own), "quota": bytes($0.own + $0.free)]) } ?? " ") {
                HStack(spacing: 12) {
                    GeometryReader { g in
                        Capsule().fill(Theme.raised)
                        // A sliver at least, where there is anything at all.
                        Capsule().fill(Theme.ink).frame(width: max(use == nil ? 0 : 4, g.size.width * (use?.share ?? 0)))
                    }
                    .frame(width: 160, height: 6)
                    .accessibilityHidden(true)
                    Text(use.map { percent($0.share) } ?? "").monospacedDigit().frame(minWidth: 48, alignment: .trailing)
                }
                .font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
            }
            if let use {
                ForEach(use.parts.filter { $0.value > 0 }.sorted { ($1.value, name($0.key)) < ($0.value, name($1.key)) }, id: \.key) { part, size in
                    SettingLine(id: "storage.\(part)", title: name(part), desc: part == .settings ? tr("Your preferences, layout state, and small lookup caches. Clearing caches shrinks this.") : nil) {
                        Text(bytes(size)).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.inkMuted)
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.open, value: use)
        .task { await measure() }
    }

    private func name(_ p: Part) -> String {
        switch p {
        case .pictures: tr("Poster thumbnails")
        case .pages: tr("App data cache")
        case .live: tr("Live TV caches")
        case .streams: tr("Stream cache")
        case .downloads: tr("Downloads")
        case .settings: tr("Settings storage")
        case .temporary: tr("Temporary files")
        }
    }

    private func bytes(_ n: Int) -> String { Int64(n).formatted(.byteCount(style: .file).locale(Locale(identifier: model.language))) }

    private func percent(_ share: Double) -> String {
        if share > 0, share < 0.001 { return "<" + 0.001.formatted(.percent.precision(.fractionLength(1)).locale(Locale(identifier: model.language))) }
        return share.formatted(.percent.precision(.fractionLength(share >= 0.1 ? 0 : 1)).locale(Locale(identifier: model.language)))
    }

    private func measure() async {
        let own = TorrentStore(settings: model.settings).folder.map { URL(filePath: $0, directoryHint: .isDirectory).appending(path: "harbor-stream-cache", directoryHint: .isDirectory) }
        let saved = model.extras.downloads.items.flatMap { [$0.file, URL(filePath: $0.partPath)] }
        use = await Task.detached(priority: .userInitiated) {
            func size(_ places: [URL]) -> Int { KeptCache.size(of: KeptCache.files(in: places)).bytes }
            let caches = AppPaths.caches, engine = caches.appending(path: "engine", directoryHint: .isDirectory)
            let live = [caches.appending(path: "guides", directoryHint: .isDirectory), AppPaths.support.appending(path: "LiveTV", directoryHint: .isDirectory)]
            var u = Use()
            u.parts[.pictures] = KeptCache.pictures.size().bytes
            u.parts[.temporary] = KeptCache.temporary.size().bytes
            u.parts[.live] = size(live)
            u.parts[.streams] = size([engine] + (own.map { [$0] } ?? []))
            u.parts[.downloads] = saved.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0) }
            u.parts[.settings] = size([AppPaths.support]) - size([live[1]]) + size([URL.libraryDirectory.appending(path: "Preferences/\(AppPaths.bundleId).plist", directoryHint: .notDirectory)])
            u.parts[.pages] = max(0, size([caches]) - size([engine, live[0]]) - (u.parts[.pictures] ?? 0) - (u.parts[.temporary] ?? 0))
            u.free = Int((try? AppPaths.support.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? 0)
            return u
        }.value
    }
}

/// What Harbor remembers of sources and of the shows to go on with, each to be forgotten.
struct RememberedPart: View {
    let model: AppModel
    @State private var cleared: String?
    @State private var turn = 0

    var body: some View {
        let _ = turn
        SettingLines {
            line("cache.sources", tr("Stream picker cache"), tr("Remembered source lists per title. Clears stale results after changing addons or debrid."), model.mind.shelf.count) { model.mind.shelf.clear() }
            line("cache.dead", tr("Dead stream marks"), tr("Sources Harbor flagged as broken. Clear to give them another chance."), model.deadSources.count) {
                model.deadSources.clearAll()
                model.failedSources.clear()
            }
            line("cache.continue", tr("Continue Watching suggestions cache"), tr("Resurface picks for the home rail. Rebuilds overnight."), model.keptShows.count) {
                model.keptShows = [:]
                model.refreshContinue()
            }
        }
        .animation(Motion.quick, value: cleared)
    }

    private func line(_ id: String, _ title: String, _ about: String, _ n: Int, _ clear: @escaping () -> Void) -> some View {
        let ask = {
            model.center.confirm(tr("Clear {name}", ["name": title]), about, tr("Clear")) {
                clear()
                turn += 1
                cleared = id
                Task { try? await Task.sleep(for: .seconds(2.2)); if cleared == id { cleared = nil } }
            }
        }
        return SettingLine(id: id, title: title, desc: about + "\n" + tr("{n} entries", ["n": n]), press: n == 0 ? nil : ask) {
            Button(action: ask) { Text(cleared == id ? tr("Cleared") : tr("Clear")).contentTransition(.opacity) }.buttonStyle(.setting).disabled(n == 0)
        }
    }
}
