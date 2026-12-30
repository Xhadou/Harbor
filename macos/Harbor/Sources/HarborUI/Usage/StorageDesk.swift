import Foundation
import HarborEngine
import HarborKit
import Observation
import SwiftUI

/// What takes room on this device, and how it is made: the parts, the downloads by title, what goes after it was
/// watched, and the limit for all downloads.
@MainActor
@Observable
final class StorageDesk {
    struct Part: Identifiable, Equatable, Sendable {
        /// `lists`: pages, lists, guides and what is only there for a moment. `settings` is always kept.
        enum ID: String, CaseIterable, Sendable { case downloads, streams, pictures, lists, settings }
        let id: ID
        var bytes: Int64
        /// How much of it `clear` takes: of the downloads only those the open profile sees, and none that plays.
        var goes: Int64
        var canGo: Bool { id != .settings }
        /// Ticked as the page opens: what is made again by itself is, a download never.
        var isCache: Bool { id != .settings && id != .downloads }
    }

    /// Some downloads, as they are named before they go.
    struct Amount: Equatable, Sendable {
        var count = 0
        var bytes: Int64 = 0
    }

    @ObservationIgnored private unowned let app: AppModel
    /// The largest first; empty until `measure` was through.
    private(set) var parts: [Part] = []
    /// What is free on the disk Harbor keeps its things on.
    private(set) var free: Int64 = 0
    /// Something is being cleared.
    private(set) var clearing = false
    /// The open profile's own mark on each download, once it was looked up; a show's episodes each have theirs.
    private(set) var watched: Set<String> = []
    private var watchedOf: String?
    @ObservationIgnored private var shows: [String: (meta: Meta?, at: ContinuousClock.Instant)] = [:]
    @ObservationIgnored private var round: Task<Void, Never>?
    @ObservationIgnored private var sweeping = false
    /// What sources said of the size of downloads that began by themselves.
    @ObservationIgnored private var coming: [String: Int64] = [:]
    private var rule: DeleteWatched
    private var most: Int?

    static let every = Duration.seconds(30)
    private static let ruleKey = "storage.deleteWatched", fromKey = "storage.deleteWatched.from", mostKey = "storage.downloadsLimitGb"

    init(app: AppModel) {
        self.app = app
        rule = app.store.string(Self.ruleKey).flatMap(DeleteWatched.init) ?? .never
        most = app.store.string(Self.mostKey).flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
    }

    /// Whether the open profile may see this page and Data usage: a child has neither.
    var mayBeSeen: Bool { app.active.map { !$0.kid } ?? false }
    private var downloads: DownloadCenter { app.extras.downloads }
    private var finished: [DownloadItem] { mayBeSeen ? downloads.items.filter { $0.status == .done } : [] }

    // MARK: Sizes

    /// Where the torrents' pieces lie unless a folder was chosen for them.
    nonisolated static var streams: URL { AppPaths.caches.appending(path: "engine/engine", directoryHint: .isDirectory) }

    /// Looks at the files, and at what of the downloads was watched.
    func measure() async {
        async let marks: Void = look()
        let own = TorrentStore(settings: app.settings).folder.map { URL(filePath: $0, directoryHint: .isDirectory).appending(path: "harbor-stream-cache", directoryHint: .isDirectory) }
        func files(_ all: [DownloadItem]) -> [URL] { all.flatMap { [$0.file, URL(filePath: $0.partPath)] } }
        let saved = files(downloads.all), mine = files(downloads.items.filter { !plays($0) }), folder = downloads.folder
        let (found, room) = await Task.detached(priority: .userInitiated) {
            func size(_ places: [URL]) -> Int64 { Int64(KeptCache.size(of: KeptCache.files(in: places)).bytes) }
            func size(of files: [URL]) -> Int64 { Int64(KeptCache.size(of: files).bytes) }
            let support = AppPaths.support, streams = [Self.streams] + (own.map { [$0] } ?? [])
            // Beside the torrents' pieces the engine keeps its own things, which nothing here takes away.
            let engine = max(0, size([AppPaths.caches.appending(path: "engine", directoryHint: .isDirectory)]) - size([Self.streams]))
            // On a phone they lie among the app's other things.
            let within = folder.path.hasPrefix(support.path + "/")
            // Among them the app's own list of them, which stays.
            let films = within ? size([folder]) - size(of: [folder.appending(path: "list.json", directoryHint: .notDirectory)]) : 0
            let settings = size([support]) - films + size([URL.libraryDirectory.appending(path: "Preferences/\(AppPaths.bundleId).plist", directoryHint: .notDirectory)]) + engine
            let pictures = Int64(KeptCache.pictures.size().bytes), lists = Int64(KeptCache.lists.reduce(0) { $0 + $1.size().bytes } + URLCache.shared.currentDiskUsage), stream = size(streams)
            let parts = [
                Part(id: .downloads, bytes: max(films, size(of: saved)), goes: size(of: mine)),
                Part(id: .streams, bytes: stream, goes: stream), Part(id: .pictures, bytes: pictures, goes: pictures), Part(id: .lists, bytes: lists, goes: lists),
                Part(id: .settings, bytes: max(0, settings), goes: 0),
            ]
            let free = (try? support.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? 0
            return (parts, free)
        }.value
        let next = found.filter { $0.bytes > 0 || $0.id == .settings }.sorted { ($1.bytes, $0.id.rawValue) < ($0.bytes, $1.id.rawValue) }
        if next != parts { parts = next }
        if room != free { free = room }
        // Which episodes a show has may have to be asked for: nobody waits for that to see the sizes.
        await marks
    }

    /// Removes these parts and looks again. False: something of them is still there and shouldn't be. Downloads go for
    /// good, so whoever calls this for them has asked first.
    func clear(_ ids: Set<Part.ID>) async -> Bool {
        guard mayBeSeen, !clearing else { return false }
        clearing = true
        defer { clearing = false }
        var ok = true
        if ids.contains(.downloads) { ok = await delete(downloads.items.filter { !plays($0) }) && ok }
        if ids.contains(.streams) { ok = await app.extras.clearStreams() && ok }
        let caches = (ids.contains(.pictures) ? [KeptCache.pictures] : []) + (ids.contains(.lists) ? KeptCache.lists : [])
        if !caches.isEmpty { ok = await Task.detached(priority: .userInitiated) { caches.reduce(true) { $1.clear() && $0 } }.value && ok }
        // The system empties its own cache a moment after it was told to.
        if ids.contains(.lists) { for _ in 0..<10 where URLCache.shared.currentDiskUsage > 1 << 20 { try? await Task.sleep(for: .milliseconds(50)) } }
        await measure()
        return ok
    }

    /// The player or a download reads from the stream cache: what they need of it stays.
    var streamsInUse: Bool { app.extras.opener.holdsAny || downloads.all.contains { $0.active && app.extras.keepsTorrent($0.source.infoHash ?? "") } }

    // MARK: Downloads by title

    private func film(_ d: DownloadItem, watchedAt: Int?) -> SavedFilm {
        SavedFilm(id: d.id, title: d.titleId, name: d.name, bytes: d.bytes, savedBy: d.saver, watchedAt: watchedAt)
    }

    /// The finished downloads the open profile sees, by title and the biggest first, each with how many of them it has
    /// watched. `items` are the ids of `extras.downloads[id]`.
    var titles: [SavedTitle] { StorageRules.titles(finished.map { film($0, watchedAt: isWatched($0) ? 1 : nil) }) }

    /// The profile's own mark on a download.
    func isWatched(_ d: DownloadItem) -> Bool { watchedOf == app.active?.syncId && watched.contains(d.id) }

    /// It is in the player.
    func plays(_ d: DownloadItem) -> Bool {
        guard let p = app.playback else { return false }
        return p.url == d.path || p.title.id == d.titleId && p.videoId == d.videoId
    }

    /// Of one title, or of a show some episodes. What plays stays. False: something couldn't be deleted.
    func delete(_ items: [String]) async -> Bool {
        let seen = Set(finished.map(\.id))
        return await delete(items.filter(seen.contains).compactMap { downloads[$0] }.filter { !plays($0) })
    }

    private func delete(_ all: [DownloadItem]) async -> Bool {
        var ok = true
        for d in all {
            // It may have been opened while the ones before it went.
            guard let now = downloads[d.id] else { continue }
            guard !plays(now) else { ok = false; continue }
            do { try await downloads.delete(d.id) } catch { ok = false }
        }
        return ok
    }

    // MARK: What was watched

    /// Of what `deleteWatched` deletes: watched by the open profile and not in the player. What another profile saved
    /// is left; what nobody is known to have saved (from before that was written down) goes, as this is asked first.
    var seen: [DownloadItem] { finished.filter { isWatched($0) && !plays($0) && ($0.saver == nil || $0.saver == app.active?.syncId) } }
    var watchedAmount: Amount { amount(seen) }
    private func amount(_ all: [DownloadItem]) -> Amount { Amount(count: all.count, bytes: all.reduce(0) { $0 + $1.bytes }) }

    /// Deletes what the viewer has watched, by hand: the caller has asked, with `watchedAmount`. False: something stayed.
    @discardableResult
    func deleteWatched() async -> Bool { await delete(seen) }

    /// When downloads go by themselves after they were watched. Kept for this device.
    var deletesWatched: DeleteWatched { rule }

    /// What would go at once if this were chosen now: already watched, saved by this profile. To be named before it is.
    func goesNow(under next: DeleteWatched) -> Amount { amount(due(next, from: 0)) }

    /// Chooses it. Where something would go at once, only with the very amount the viewer said yes to; else false, and
    /// nothing has changed.
    @discardableResult
    func setDeletesWatched(_ next: DeleteWatched, agreedTo said: Amount? = nil) -> Bool {
        guard mayBeSeen, let who = app.active?.syncId else { return false }
        guard next != .never else {
            rule = .never
            app.store.remove(Self.ruleKey); app.store.remove(Self.fromKey)
            return true
        }
        let now = goesNow(under: next)
        guard now.count == 0 || now == said else { return false }
        rule = next
        app.store.set(next.rawValue, for: Self.ruleKey)
        begin(who, from: 0)
        Task { await sweep() }
        return true
    }

    /// From when on what a profile watches goes by itself. For one that hasn't said yes itself that is when the choice of
    /// another first met it, so nothing it watched before goes without its having been asked.
    private var begun: [String: Int] { app.store.string(Self.fromKey).flatMap { try? JSONDecoder().decode([String: Int].self, from: Data($0.utf8)) } ?? [:] }
    private func begin(_ who: String, from: Int) {
        var all = begun
        all[who] = from
        if let d = try? JSONEncoder().encode(all) { app.store.set(String(decoding: d, as: UTF8.self), for: Self.fromKey) }
    }

    private func due(_ rule: DeleteWatched, from: Int) -> [DownloadItem] {
        guard let who = app.active?.syncId, mayBeSeen else { return [] }
        let all = finished
        let films = all.map { film($0, watchedAt: $0.watchedAt.flatMap { $0 >= from ? $0 : nil }) }
        let ids = Set(StorageRules.due(films, rule, profile: who, now: nowMs(), playing: Set(all.filter(plays).map(\.id))))
        return all.filter { ids.contains($0.id) }
    }

    /// Deletes what is due. Runs by itself while Harbor does.
    func sweep() async {
        guard rule != .never, !sweeping, let who = app.active?.syncId, mayBeSeen else { return }
        sweeping = true
        defer { sweeping = false }
        await look()
        guard app.isStillIn(who), rule != .never else { return }
        if begun[who] == nil { begin(who, from: nowMs()) }
        let all = due(rule, from: begun[who] ?? .max)
        for d in all {
            // Each is looked at again: a film may have been opened, or its mark taken back, since.
            guard app.isStillIn(who), due(rule, from: begun[who] ?? .max).contains(where: { $0.id == d.id }) else { continue }
            do { try await downloads.delete(d.id); log.info("a watched download was deleted") } catch { log.warning("a watched download could not be deleted") }
        }
    }

    /// Looks up which downloads the open profile has watched, and notes when each of its own first was.
    func look() async {
        guard let who = app.active?.syncId, mayBeSeen, app.libraryIsOurs, !app.libraryUnread else { return }
        var out = Set<String>()
        for (title, all) in Dictionary(grouping: finished, by: \.titleId) {
            guard let marks = await marks(title, all) else {
                // Not known now: as it was.
                out.formUnion(all.filter(isWatched).map(\.id)); continue
            }
            guard app.isStillIn(who) else { return }
            out.formUnion(marks)
            for d in all where d.saver == who { note(d, watched: marks.contains(d.id)) }
        }
        guard app.isStillIn(who) else { return }
        if watchedOf != who { watchedOf = who }
        if watched != out { watched = out }
    }

    private func note(_ d: DownloadItem, watched: Bool) {
        if d.seenBefore == nil {
            // Saved to be watched once more: what was so then says nothing.
            downloads.change(d.id) { $0.seenBefore = watched }
        } else if watched, d.seenBefore == false, d.watchedAt == nil {
            downloads.change(d.id) { $0.watchedAt = nowMs() }
        } else if !watched, d.watchedAt != nil || d.seenBefore == true {
            downloads.change(d.id) { $0.watchedAt = nil; $0.seenBefore = false }
        }
    }

    /// The player came to a film's end, from whatever source.
    func reachedEnd(_ r: PlaybackRequest) {
        guard let who = app.active?.syncId, mayBeSeen else { return }
        for d in finished where d.saver == who && d.watchedAt == nil && d.titleId == r.title.id && d.videoId == r.videoId {
            downloads.change(d.id) { $0.watchedAt = nowMs(); $0.seenBefore = $0.seenBefore ?? false }
        }
    }

    /// Those of a title's downloads the profile has watched; nil where that can't be told.
    private func marks(_ title: String, _ all: [DownloadItem]) async -> Set<String>? {
        guard let first = all.first else { return [] }
        let ref = TitleRef(first)
        if ref.isMovie {
            let film = Meta(id: title, type: "movie", name: first.name)
            return await app.watched(film, place: app.place(of: ref)).film ? Set(all.map(\.id)) : []
        }
        // A login's marks count along the whole list of episodes: a part of it would put them on others.
        guard let show = await show(ref, all) else { return nil }
        let place = await app.place(of: ref, imdb: show.imdbId), seen = await app.extras.lists.with(app.watched(show, place: place).episodes, show)
        return Set(all.filter { d in
            let v = show.videos.first { $0.id == d.videoId } ?? show.videos.first { $0.season == d.season && $0.episode == d.episode }
            return v.map { seen.contains($0.key) } ?? false
        }.map(\.id))
    }

    private func show(_ ref: TitleRef, _ all: [DownloadItem]) async -> Meta? {
        if let had = shows[ref.id] {
            let whole = had.meta.map { m in all.allSatisfy { d in m.videos.contains { $0.id == d.videoId || $0.season == d.season && $0.episode == d.episode } } } ?? false
            // Asked again now and then: a new episode came, or there was no network.
            if whole || had.at.duration(to: .now) < .seconds(600) { return had.meta }
        }
        let meta = try? await app.meta(ref)
        shows[ref.id] = (meta.flatMap { $0.videos.isEmpty ? nil : $0 } ?? shows[ref.id]?.meta, .now)
        return shows[ref.id]?.meta
    }

    // MARK: The limit for all downloads

    /// In gigabytes; nil: none. Nothing goes to make room: at the limit, downloads that start by themselves wait.
    var downloadsLimit: Int? {
        get { most }
        set {
            let next = newValue.flatMap { $0 > 0 ? $0 : nil }
            guard next != most else { return }
            most = next
            if let next { app.store.set(String(next), for: Self.mostKey) } else { app.store.remove(Self.mostKey) }
        }
    }

    /// Everybody's downloads, with what is still to come of those under way.
    var downloaded: Int64 {
        downloads.all.reduce(0) { sum, d in
            guard d.active else { return sum + (d.status == .done ? d.bytes : d.received) }
            return sum + max(d.received, d.total ?? coming[d.id] ?? d.source.size.map { Int64($0) } ?? 0)
        }
    }

    /// Whether a download that starts by itself may: nil bytes where the source doesn't say its size.
    func fits(_ bytes: Int64?) -> Bool {
        let used = downloaded
        // Of a size nobody knows, one byte: none starts once the limit is reached.
        return StorageRules.fits(max(1, bytes ?? 1), used: used, limitGigabytes: most)
    }
    func fits(_ s: ParsedStream) -> Bool { fits(Self.size(s)) }
    /// One that began by itself: its size counts before its server has said it.
    func began(_ id: String, _ s: ParsedStream) { coming[id] = Self.size(s) }
    private static func size(_ s: ParsedStream) -> Int64? { (DownloadSource(s.stream).size ?? s.size.map { Double($0) }).map { Int64($0) } }
    /// Why it doesn't.
    static let waits = trKey("Automatic downloads wait: the limit for downloads is reached.")

    // MARK: By itself

    func start() {
        guard round == nil else { return }
        round = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.every)
                guard let self, !Task.isCancelled else { return }
                // The marks are kept up whatever the choice is: how long ago something was watched is asked later.
                if rule == .never { await look() } else { await sweep() }
            }
        }
    }

    /// Before another account's Harbor takes this one's place.
    func leave() { round?.cancel(); round = nil }
}

extension KeptCache {
    /// What Storage calls lists and pages.
    static let lists: [KeptCache] = [.pages, .temporary]
}
