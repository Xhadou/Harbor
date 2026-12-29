import HarborKit
import Observation
import SwiftUI

/// The films and episodes on this Mac's disk, for every profile, and how far this one got in those
/// no title is known for.
@MainActor
@Observable
final class LocalFiles {
    struct Step: Equatable { var done: Int; var total: Int }

    private(set) var library = LocalLibrary() { didSet { revision += 1; made = nil } }
    private(set) var ready = false
    /// A folder being gone through.
    private(set) var step: Step?
    /// Notes being written beside the files.
    private(set) var writing: Step?
    private(set) var places = LocalPlaces()
    private(set) var revision = 0
    @ObservationIgnored private let disk: LocalLibraryStore
    @ObservationIgnored private let store: Store
    @ObservationIgnored private var profile: String?
    @ObservationIgnored private var made: [LocalGroup]?
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// The last of the writes, for the app to wait for before it goes.
    @ObservationIgnored private(set) var saving: Task<Void, Never>?

    init(store: Store, file: URL) {
        self.store = store
        disk = LocalLibraryStore(file: file)
        loading = Task { [weak self, disk] in
            let kept = await disk.load()
            guard let self else { return }
            if let kept { library = kept }
            ready = true
        }
    }

    func use(_ profile: String?) {
        self.profile = profile
        places = profile.map { LocalPlaces(store, profile: $0) } ?? LocalPlaces()
    }

    func loaded() async { await loading?.value }

    var groups: [LocalGroup] {
        if let made { return made }
        let g = library.groups
        made = g
        return g
    }

    /// Nothing is changed before what is kept has been read, or it would be written over.
    @discardableResult
    func change<T>(_ body: (inout LocalLibrary) -> T) async -> T {
        await loaded()
        var next = library
        let out = body(&next)
        guard next != library else { return out }
        withAnimation(Motion.quick) { library = next }
        let before = saving
        saving = Task { [disk] in
            await before?.value
            do { try await disk.save(next) } catch { log.error("the local library wasn't written") }
        }
        return out
    }

    func place(_ id: String, offsetMs: Int, durationMs: Int) {
        guard let profile else { return }
        places.put(id, .init(offsetMs: offsetMs, durationMs: durationMs, at: nowMs()))
        places.keep(store, profile: profile)
    }

    // MARK: Folders

    /// The videos of a folder. Without `restoring`, what was taken out of the library stays out.
    func look(in folder: String, leastMB: Double, restoring: Bool) async throws -> [FolderScan.Found] {
        await loaded()
        let found = try await Task.detached(priority: .userInitiated) { try FolderScan.files(in: folder, leastMB: leastMB) }.value
        return restoring ? found : found.filter { !library.removed.contains($0.path) }
    }

    /// Finds out what the files are and takes them in. How many came in.
    func take(_ found: [FolderScan.Found], _ mode: FileMatching.Mode, folder: String, restoring: Bool, browsing: Browsing?) async -> Int {
        guard step == nil, !found.isEmpty else { return 0 }
        withAnimation(Motion.quick) { step = Step(done: 0, total: found.count) }
        defer { withAnimation(Motion.quick) { step = nil } }
        var lookup: FileMatching.Lookup?
        if let browsing {
            let once = OnceMatched(browsing)
            lookup = { await once.match($0, $1, $2) }
        }
        let matching = FileMatching(lookup: lookup)
        var out: [LocalFile] = []
        await withTaskGroup(of: LocalFile.self) { group in
            var next = found.makeIterator()
            for _ in 0..<4 { if let f = next.next() { group.addTask { await matching.entry(f, mode, folder: folder) } } }
            while let done = await group.next() {
                out.append(done)
                step?.done = out.count
                if let f = next.next() { group.addTask { await matching.entry(f, mode, folder: folder) } }
            }
        }
        return await change { $0.add(out, restoring: restoring) }
    }

    /// What is new in the folders there are.
    func catchUp(_ mode: FileMatching.Mode?, leastMB: Double, browsing: Browsing?) async -> Int {
        await loaded()
        var new = 0
        for folder in library.folders where step == nil {
            guard let found = try? await look(in: folder.path, leastMB: leastMB, restoring: false) else { continue }
            let known = Set(library.files.map(\.path)), fresh = found.filter { !known.contains($0.path) }
            guard !fresh.isEmpty else { continue }
            let how: FileMatching.Mode
            if let mode { how = mode } else { how = await Task.detached { FileMatching.notes(fresh) }.value > 0 ? .nfo : .tmdb }
            new += await take(fresh, how, folder: folder.path, restoring: false, browsing: browsing)
        }
        return new
    }

    // MARK: Notes beside the files

    /// How many titles got theirs, and why the last that didn't has none.
    func write(_ groups: [LocalGroup], with export: FileExport) async -> (done: Int, failed: Int, why: FileExport.Failure?) {
        guard writing == nil else { return (0, 0, nil) }
        withAnimation(Motion.quick) { writing = Step(done: 0, total: groups.count) }
        defer { withAnimation(Motion.quick) { writing = nil } }
        var done = 0, failed = 0, why: FileExport.Failure?
        for g in groups {
            // Each version of a film has its own beside it.
            for files in g.isShow ? [g.files] : g.files.map({ [$0] }) {
                do {
                    let art = try await export.write(files), ids = Set(files.map(\.id))
                    await change { l in l.change(ids) { f in f.localArt = LocalFile.Art(poster: art.poster ?? f.localArt?.poster, logo: art.logo ?? f.localArt?.logo, backdrop: art.backdrop ?? f.localArt?.backdrop) } }
                    done += files == g.files || files[0] == g.files[0] ? 1 : 0
                } catch {
                    if g.isShow || files[0] == g.files[0] { failed += 1 }
                    why = error as? FileExport.Failure
                }
            }
            writing?.done += 1
        }
        return (done, failed, why)
    }
}

extension LocalFile {
    /// The title for the page and the player. Its picture is never the one on the disk: this goes to
    /// the account with the place it was left at.
    var ref: TitleRef {
        TitleRef(id: titleId, type: type == .show ? "series" : "movie", name: title, poster: poster ?? imdbId.map { "https://images.metahub.space/poster/medium/\($0)/img" },
                 releaseInfo: year.map(String.init), genres: genres ?? [])
    }

    var videoId: String { type == .show ? "\(titleId):\(season ?? 0):\(episode ?? 0)" : titleId }

    var isThere: Bool {
        var folder: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &folder) && !folder.boolValue
    }
}

extension LocalGroup {
    var ref: TitleRef { head.ref }
    var identity: ServerIdentity { ServerIdentity(tmdbId: head.tmdbId, imdbId: head.imdbId) }
    var ids: Set<String> { Set(files.map(\.id)) }
}

extension PlaybackRequest {
    mutating func take(_ f: LocalFile) {
        let p = f.parsed
        file = f; source = nil; home = nil
        url = f.path
        addon = tr("Local files")
        bingeGroup = nil
        sourceLabel = [tr("Local files"), SourceDescription.facts(p).quality].joined(separator: " · ")
        hdr = p.hdrFormat?.rawValue
    }
}
