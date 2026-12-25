import Foundation
import HarborKit

/// Where this phone keeps its saved films and the list of them: a folder of the app's own, out of every backup. It goes
/// with the account's other things when somebody else signs in, and with the account when that is deleted.
struct DownloadPlace: Sendable {
    let folder: URL

    static let own = DownloadPlace(folder: AppPaths.support.appending(path: "Downloads", directoryHint: .isDirectory))

    private var list: URL { folder.appending(path: "list.json") }
    /// A list that made no sense, kept for whoever can read it.
    private var aside: URL { folder.appending(path: "list-unread.json") }

    /// The list is there and can't be read for now: the phone hasn't been unlocked since it was switched on.
    struct Shut: Error {}

    /// Made where it isn't there, and marked: whatever comes to lie in it is left out of backups with it.
    func make() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var f = folder, v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? f.setResourceValues(v)
    }

    /// iOS moves an app's folder with every update, so a file is written down by its name alone. `now`: what was saved
    /// while the list couldn't be read, and isn't in it.
    func kept(besides now: [DownloadItem] = []) throws(Shut) -> [DownloadItem] {
        guard FileManager.default.fileExists(atPath: list.path) else { return [] }
        guard let data = try? Data(contentsOf: list) else { throw Shut() }
        guard var all = try? JSONDecoder().decode([DownloadItem].self, from: data) else { putAside(); return [] }
        // One of nobody's could be neither seen nor deleted.
        all.removeAll { $0.owner == nil }
        sweep(all + now)
        return all.map { var d = $0; d.path = folder.appending(path: $0.path).path(percentEncoded: false); return d }
    }

    func keep(_ all: [DownloadItem]) {
        make()
        let short = all.map { var d = $0; d.path = d.file.lastPathComponent; return d }
        // Addresses of sources can hold a key: nobody else's to read, and in no backup.
        try? JSONEncoder().encode(short).write(to: list, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func putAside() {
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: list, to: aside)
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: aside.path)
    }

    /// Files no download stands for any more: the app was ended between the two. What lay here before a list that
    /// made no sense may be somebody's film, and stays.
    private func sweep(_ all: [DownloadItem]) {
        let since = (try? FileManager.default.attributesOfItem(atPath: aside.path))?[.modificationDate] as? Date ?? .distantPast
        for f in strays(all) {
            if let made = try? f.resourceValues(forKeys: [.creationDateKey]).creationDate, made > since { try? FileManager.default.removeItem(at: f) }
        }
    }

    private func strays(_ all: [DownloadItem]) -> [URL] {
        let known = Set(all.flatMap { [$0.file.lastPathComponent, URL(filePath: $0.partPath).lastPathComponent] } + [list, aside].map(\.lastPathComponent))
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey, .fileSizeKey])) ?? []).filter { !known.contains($0.lastPathComponent) }
    }

    // MARK: What a list that made no sense left

    /// The files of it, each with what is there of the rest of it, by name.
    func left(besides all: [DownloadItem]) -> [LeftFile] {
        guard FileManager.default.fileExists(atPath: aside.path) else { return [] }
        return Dictionary(grouping: strays(all)) { $0.pathExtension == PhoneFetcher.ext ? $0.deletingPathExtension().lastPathComponent : $0.lastPathComponent }
            .map { LeftFile(name: $0, files: $1, bytes: $1.reduce(0) { $0 + PhoneFetcher.size($1) }) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// With the last of them the list goes too: it stands for nothing any more.
    func forgetAside(besides all: [DownloadItem]) { if left(besides: all).isEmpty { try? FileManager.default.removeItem(at: aside) } }
}

/// A file no list says anything of but its name.
struct LeftFile: Identifiable, Equatable {
    let name: String, files: [URL], bytes: Int64
    var id: String { name }
}

/// Whether there is room, and what is said where there isn't.
enum DownloadRoom {
    /// Left to the phone, which stops working well with less.
    static let reserve: Int64 = 500_000_000

    /// `coming`: what the downloads under way still bring.
    static func holds(_ bytes: Int64, free: Int64, coming: Int64 = 0) -> Bool { free - coming - bytes >= reserve }

    /// What a download that is under way still brings.
    static func rest(_ d: DownloadItem) -> Int64 {
        guard d.status == .downloading, let size = d.total ?? d.source.size.map({ Int64($0) }) else { return 0 }
        return max(0, size - d.received)
    }

    /// What iOS would make free for something the person asked for.
    static func free(_ environment: [String: String] = HarborEnvironment.current) -> Int64 {
        if let said = environment["HARBOR_DEV_FREE"].flatMap(Int64.init) { return said }
        // Not a URL that is kept: that one would go on saying what it said first.
        return (try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
    }
}

/// Why a file wasn't brought.
enum FetchTrouble: Error, Equatable {
    /// It comes in pieces (HLS, DASH): there is no file to save.
    case pieces
    /// A page or a note in the film's place.
    case noFilm
    /// It ends early time after time, and can't go on from there.
    case breaksOff
    case refused(Int)
    case noRoom
    case network
    case disk

    var words: String {
        switch self {
        case .pieces: tr("This source can only be streamed, not downloaded. Pick another one.")
        case .noFilm, .refused: tr("Couldn't start this download. Try another source.")
        case .breaksOff: tr("This source keeps breaking off. Try another source.")
        case .noRoom: tr("There isn't enough space for this download. Delete something, then try again.")
        case .network: tr("Download failed. Check your connection and try again.")
        case .disk: tr("Something went wrong. Try again.")
        }
    }

    /// An address says by its name that it leads to a list of pieces.
    static func isInPieces(_ address: String) -> Bool { URL(string: address).map(DownloadName.isInPieces) ?? false }

    /// What a server sent, judged as the Mac's engine does; nil: a film.
    static func of(status: Int?, kind: String?, bytes: Int64, head: Data) -> (any Error)? {
        if let status, !(200..<300).contains(status) { return [401, 403, 404, 410].contains(status) ? AddressGone(status: status) : FetchTrouble.refused(status) }
        let kind = kind?.lowercased() ?? ""
        if kind.contains("mpegurl") || kind.contains("dash+xml") || head.starts(with: Data("#EXTM3U".utf8)) { return FetchTrouble.pieces }
        if kind.hasPrefix("text/") || ["html", "json", "xml"].contains(where: kind.contains) || bytes < 65_536 { return FetchTrouble.noFilm }
        return nil
    }
}
