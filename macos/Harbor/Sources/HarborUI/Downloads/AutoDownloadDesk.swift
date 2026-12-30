import HarborKit
import Observation
import SwiftUI

/// Shows that save their new episodes by themselves while Harbor runs (auto-download/runner.ts). One list
/// for the Mac, beside its downloads; the profile that is on lends its addons and services.
@MainActor
@Observable
final class AutoDownloadDesk {
    @ObservationIgnored private unowned let app: AppModel
    private(set) var all: [AutoSeries] = []
    private(set) var running = false
    /// The show being looked at.
    private(set) var checking: String?
    private(set) var checksAt: Int?
    @ObservationIgnored private var round: Task<Void, Never>?

    static let first = Duration.seconds(30), every = Duration.seconds(6 * 60 * 60), budget = Duration.seconds(8 * 60)

    init(app: AppModel) {
        self.app = app
        if let data = try? Data(contentsOf: Self.file) { all = (try? JSONDecoder().decode([AutoSeries].self, from: data)) ?? [] }
    }

    subscript(id: String) -> AutoSeries? { all.first { $0.id == id } }

    /// A profile came in; the rounds go on through a change of profile.
    func begin() {
        guard round == nil else { return }
        checksAt = nowMs() + Int(Self.first.components.seconds) * 1000
        round = Task { [weak self] in
            var wait = Self.first
            while !Task.isCancelled {
                try? await Task.sleep(for: wait)
                guard let self else { return }
                // What is saved here is no child's to start, and with nobody in there are no addons.
                while !all.isEmpty, app.active == nil || !app.canDownload { try? await Task.sleep(for: .seconds(30)) }
                await check()
                wait = Self.every
                checksAt = nowMs() + Int(wait.components.seconds) * 1000
            }
        }
    }

    // MARK: The list

    func toggle(_ t: TitleRef) { self[t.id] == nil ? add(t) : remove(t.id) }

    func add(_ t: TitleRef) {
        guard self[t.id] == nil else { return }
        keep([AutoSeries(id: t.id, title: t.name, poster: t.poster, type: t.type, addedAt: nowMs())] + all)
    }

    func remove(_ id: String) { keep(all.filter { $0.id != id }) }

    func change(_ id: String, _ edit: (inout AutoSeries) -> Void) {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        var next = all
        edit(&next[i])
        keep(next)
    }

    /// Nothing changes on screen that isn't on the disk: this is a rule, not a passing state.
    private func keep(_ next: [AutoSeries]) {
        guard next != all else { return }
        do {
            try JSONEncoder().encode(next).write(to: Self.file, options: .atomic)
            withAnimation(Motion.pick(Motion.quick, reduce: app.reduceMotion)) { all = next }
        } catch {
            app.say(tr("Could not save automatic download settings. Your previous settings were kept."), "exclamationmark.triangle")
        }
    }

    private static var file: URL { AppPaths.support.appending(path: AutoSeries.file) }

    // MARK: Looking

    func check() async {
        guard !running, !all.isEmpty, app.canDownload, app.active != nil, !app.extras.usage.waitsForWifi else { return }
        withAnimation(Motion.quick) { running = true }
        let work = Task { for s in all { if Task.isCancelled { break }; await look(at: s.id); try? await Task.sleep(for: .milliseconds(500)) } }
        let limit = Task { try? await Task.sleep(for: Self.budget); if !Task.isCancelled { work.cancel() } }
        await work.value
        limit.cancel()
        withAnimation(Motion.quick) { running = false; checking = nil }
    }

    private func look(at id: String) async {
        guard let s = self[id], s.type == "series" || s.type == "anime" else { return }
        withAnimation(Motion.quick) { checking = id }
        let meta = try? await app.meta(TitleRef(id: s.imdbId ?? s.id, type: "series", name: s.title))
        guard !Task.isCancelled else { return }
        change(id) { s in
            s.lastCheckedAt = nowMs()
            s.lastError = meta == nil ? trKey("couldn't load episodes") : nil
            guard let meta else { return }
            s.nextAirDate = AutoSeries.nextAir(meta.videos, now: nowMs())
            if s.imdbId == nil, meta.id.hasPrefix("tt") { s.imdbId = meta.id }
            if s.stop.kind == .count, s.stop.from == nil { s.stop.from = s.grabbedCount }
        }
        guard let meta, let now = self[id] else { return }
        let title = TitleRef(meta), center = app.extras.downloads
        let due = now.due(meta.videos, now: nowMs()) { v in
            center.items.contains { [id, meta.id].contains($0.titleId) && $0.season == v.season && $0.episode == v.episode && $0.status != .canceled && $0.status != .error }
        }
        var tried = 0, found = 0, waits = false
        await inPairs(due) { [self] v in
            guard let now = self[id], now.left != 0, !now.grabbedKeys.contains(now.key(v)) else { return }
            tried += 1
            guard let pick = await app.bestDownload(title, v, maxHeight: now.maxHeight, peers: now.allowP2p), !Task.isCancelled else { return }
            found += 1
            guard app.extras.storage.fits(pick.parsed) else { waits = true; return }
            guard !app.extras.usage.waitsForWifi else { return }
            // Another was taken while this one was looked for, and that was the last.
            guard self[id].map({ $0.left != 0 }) == true, let made = center.add(title, video: v, videoId: v.id, source: pick.parsed, label: BestDownload.label(pick.parsed)) else { return }
            app.extras.storage.began(made, pick.parsed)
            change(id) { $0.took(v) }
        }
        if waits { change(id) { $0.lastError = StorageDesk.waits } }
        if tried > 0, found == 0, !Task.isCancelled { change(id) { $0.lastError = trKey("no sources found") } }
    }
}

/// Two at once, no more: each asks every addon and service there is.
@MainActor func inPairs<T: Sendable>(_ items: [T], _ work: @escaping @MainActor (T) async -> Void) async {
    var next = items.makeIterator()
    await withTaskGroup(of: Void.self) { group in
        for _ in 0..<2 { if let i = next.next() { group.addTask { await work(i) } } }
        while await group.next() != nil { if !Task.isCancelled, let i = next.next() { group.addTask { await work(i) } } }
    }
}

extension AppModel {
    /// The best source of an episode that can really be saved: what a service holds has given its link.
    func bestDownload(_ title: TitleRef, _ v: Video, maxHeight: Int? = nil, peers: Bool) async -> ScoredStream? {
        let ranked = await sources(SourcesRequest(title: title, videoId: v.id, episode: v), balanced: true)
        let desk = await extras.debrids.current(), torrents = extras.debrids.torrents
        for s in BestDownload.candidates(ranked, services: desk.slugs, maxHeight: maxHeight, peers: peers, links: DownloadHost.savesLinks) {
            if Task.isCancelled { return nil }
            if TorrentSource(s.parsed.stream) == nil { return s }
            if !SourceRoute.isHeld(s.parsed, by: desk.slugs), torrents.allows(s.parsed) { return s }
            if (try? await desk.link(s.parsed, episode: EpisodeHint(season: v.season, episode: v.episode))) != nil { return s }
        }
        return nil
    }
}
