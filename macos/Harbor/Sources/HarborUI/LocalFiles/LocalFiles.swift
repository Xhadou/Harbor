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

// MARK: Files as titles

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

// MARK: What pressing one does

extension AppModel {
    private var leastMB: Double { setting("localMinFileSizeMb")?.double ?? 50 }
    private var scanMode: FileMatching.Mode? { setting("localScanMode")?.string.flatMap(FileMatching.Mode.init) }
    /// To ask TMDB with; none without a key.
    private var matcher: Browsing? { browse.flatMap { $0.hasKey ? $0.browsing : nil } }

    /// The files on the disk of what is asked for.
    func onDisk(_ r: SourcesRequest) async -> [LocalFile] {
        await local.loaded()
        if LocalFile.isOwnId(r.title.id) { return local.library.file(titleId: r.title.id).map(local.library.versions) ?? [] }
        return identity(r).map { local.library.files(of: $0, r.title.isMovie ? .movie : .series) } ?? []
    }

    /// A film plays, or asks which of its versions; a show lists its episodes.
    func openLocal(_ g: LocalGroup) {
        if g.isShow { chooseLocalEpisode(g) } else if g.files.count == 1 { playLocal(g.files[0]) } else {
            chooseCopy(of: SourcesRequest(title: g.ref, videoId: g.head.videoId), g.files.map(HeldCopy.local), poster: g.head.art)
        }
    }

    func playLocal(_ f: LocalFile, startMs: Int? = nil) {
        Task {
            let known = await browse?.resolved(f.ref) ?? f.ref
            var videoId = known.isMovie ? known.id : "\(known.id):\(f.season ?? 0):\(f.episode ?? 0)", meta: Meta?, there: Video?
            if !known.isMovie {
                meta = await soon(known)
                there = meta?.videos.first { $0.season == f.season && $0.episode == f.episode }
                videoId = there?.id ?? videoId
            }
            await play(.local(f), for: SourcesRequest(title: known, videoId: videoId, episode: there, startMs: startMs), meta: meta)
        }
    }

    private func chooseLocalEpisode(_ g: LocalGroup) {
        let lib = local.library, menu = { (f: LocalFile) in MenuButton.MenuItem(title: tr("Show in folder")) { self.showInFinder(f) } }
        let held = g.episodes.map { v -> HeldEpisode in
            let f = v[0], place = local.places.places[f.id]
            return HeldEpisode(id: f.id, span: f.span ?? EpisodeSpan(season: f.season ?? 0, episode: f.episode ?? 0, episodeEnd: f.episode ?? 0), file: f.filename,
                               quality: v.count > 1 ? tr("{n} versions", ["n": v.count]) : f.resolution?.uppercased(),
                               progress: place.map { $0.durationMs > 0 ? Double($0.offsetMs) / Double($0.durationMs) : 0 } ?? 0, menu: v.count == 1 ? [menu(f)] : [])
        }
        desk.ask { close in
            EpisodeChooser(model: self, title: g.ref, poster: g.head.art, note: held.count == 1 ? tr("1 episode on disk") : tr("{n} episodes on disk", ["n": held.count]), place: tr("on disk"),
                           episodes: held, pick: { e in
                               guard let f = lib.files.first(where: { $0.id == e.id }) else { return }
                               let all = lib.versions(of: f)
                               if all.count == 1 { self.playLocal(f) } else {
                                   self.chooseCopy(of: SourcesRequest(title: f.ref, videoId: f.videoId), all.map(HeldCopy.local), poster: f.art)
                               }
                           }, close: close)
        }
    }

    func showInFinder(_ f: LocalFile) {
        guard f.isThere else { return say(tr("This local file is no longer available."), "exclamationmark.triangle") }
        NSWorkspace.shared.activateFileViewerSelecting([f.url])
    }

    func identify(_ g: LocalGroup) {
        guard let b = browse, active?.kid != true else { return }
        desk.ask { close in
            MatchDialog(session: b, file: g.head.filename, count: g.files.count, words: g.head.title, movie: !g.isShow, done: { [local] m, identity, movie in
                await local.change { $0.identify(g.ids, as: m, identity, movie: movie) }
            }, close: close)
        }
    }

    // MARK: Folders

    func addFolder() {
        // For trying it without the panel, which only the pointer reaches.
        if let path = environment["HARBOR_DEV_FOLDER"] { return readFolder(path, restoring: true) }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = tr("Choose folder")
        panel.directoryURL = URL.moviesDirectory
        let done: @Sendable (NSApplication.ModalResponse) -> Void = { answer in
            MainActor.assumeIsolated { if answer == .OK, let folder = panel.url { self.readFolder(folder.path(percentEncoded: false), restoring: true) } }
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow { panel.beginSheetModal(for: window, completionHandler: done) } else { panel.begin(completionHandler: done) }
    }

    /// Looks what is in it and asks how to go about it.
    func readFolder(_ path: String, restoring: Bool) {
        let folder = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        guard local.step == nil else { return }
        Task {
            do {
                let found = try await local.look(in: folder, leastMB: leastMB, restoring: restoring)
                guard !found.isEmpty else { return say(tr("No video files found in that folder."), "folder") }
                let notes = await Task.detached { FileMatching.notes(found) }.value
                desk.ask { close in
                    ImportDialog(notes: notes, close: close) { mode in
                        close()
                        self.change("localScanMode", .string(mode.rawValue))
                        Task { _ = await self.local.take(found, mode, folder: folder, restoring: restoring, browsing: self.matcher) }
                    }
                }
            } catch { say(tr("Couldn't scan that folder."), "exclamationmark.triangle") }
        }
    }

    /// New files in the folders there are, each time the page is opened.
    func catchUpFolders() async {
        guard flag("localAutoScan"), active?.kid != true else { return }
        let new = await local.catchUp(scanMode, leastMB: leastMB, browsing: matcher)
        if new > 0 { say(new == 1 ? tr("Added 1 new title from your folders") : tr("Added {n} new titles from your folders", ["n": new]), "folder.badge.plus") }
    }

    func showFolders() { desk.ask { close in FoldersDialog(model: self, close: close) } }

    func removeFolder(_ f: LocalLibrary.Folder) {
        desk.ask { _ in
            ConfirmDialog(title: tr("Remove folder?"), text: tr("Remove this folder and its {n} items? Files on your disk are not deleted.", ["n": f.count]), action: tr("Remove folder"), danger: true, go: {
                await self.local.change { $0.removeFolder(f.path) }
                self.say(tr("Removed folder from your library"), "folder.badge.minus")
            }, close: { if self.local.library.folders.isEmpty { self.desk.close() } else { self.showFolders() } })
        }
    }

    func removeLocal(_ groups: [LocalGroup], done: @escaping () -> Void = {}) {
        let ids = groups.reduce(into: Set<String>()) { $0.formUnion($1.ids) }
        let go: () async -> Void = { [local] in await local.change { $0.remove(ids) }; done() }
        guard ids.count > 1 else { Task { await go() }; return }
        let one = groups.count == 1 ? groups[0].head.title : nil
        desk.ask { close in
            ConfirmDialog(title: one ?? tr("Remove"), text: one != nil ? tr("Remove {count} entries from the local library? Files on disk are kept.", ["count": ids.count])
                              : tr("Remove {n} items from your library? Files on your disk are not deleted.", ["n": groups.count]), action: tr("Remove"), danger: true, go: go, close: close)
        }
    }

    // MARK: Notes beside the files

    func exportLocal(_ groups: [LocalGroup]) {
        guard let b = browse, b.hasKey else { return say(tr("Add a TMDB key to export metadata."), "key") }
        let known = groups.filter { $0.files.contains { $0.tmdbId != nil } }
        guard !known.isEmpty else { return say(groups.count == 1 ? tr("Identify this title before exporting.") : tr("Select identified titles to export."), "questionmark.circle") }
        Task {
            let r = await local.write(known, with: FileExport(browsing: b.browsing, settings: settings, http: DevTmdb.http))
            switch (r.done, r.failed) {
            case (0, 0): break
            case (1, 0): say(tr("Saved .nfo and artwork"), "checkmark")
            case (let n, 0): say(tr("Exported {n} titles", ["n": n]), "checkmark")
            case (0, 1): say(tr("Export failed: {reason}", ["reason": Self.words(r.why)]), "exclamationmark.triangle")
            case (let n, let failed): say(tr("Exported {ok}, {fail} failed", ["ok": n, "fail": failed]), "exclamationmark.triangle")
            }
        }
    }

    private static func words(_ f: FileExport.Failure?) -> String {
        switch f {
        case .unwritable: tr("The folder can't be written to.")
        case .noDetails: tr("TMDB didn't answer.")
        default: tr("unknown error")
        }
    }
}
