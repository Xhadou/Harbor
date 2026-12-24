import Foundation
import HarborKit

/// Where this phone keeps its saved films and the list of them: a folder of the app's own, out of every backup. It goes
/// with the account's other things when somebody else signs in, and with the account when that is deleted.
struct DownloadPlace: Sendable {
    let folder: URL

    static let own = DownloadPlace(folder: AppPaths.support.appending(path: "Downloads", directoryHint: .isDirectory))

    private var list: URL { folder.appending(path: "list.json") }

    /// Made where it isn't there, and marked: whatever comes to lie in it is left out of backups with it.
    func make() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var f = folder, v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? f.setResourceValues(v)
    }

    /// iOS moves an app's folder with every update, so a file is written down by its name alone.
    func kept() -> [DownloadItem] {
        guard let data = try? Data(contentsOf: list), let all = try? JSONDecoder().decode([DownloadItem].self, from: data) else { return [] }
        sweep(all)
        return all.map { var d = $0; d.path = folder.appending(path: $0.path).path(percentEncoded: false); return d }
    }

    func keep(_ all: [DownloadItem]) {
        make()
        let short = all.map { var d = $0; d.path = d.file.lastPathComponent; return d }
        // Addresses of sources can hold a key: nobody else's to read, and in no backup.
        try? JSONEncoder().encode(short).write(to: list, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Files no download stands for any more: the app was ended between the two.
    private func sweep(_ all: [DownloadItem]) {
        let known = Set(all.flatMap { [$0.path, $0.partPath] } + [list.lastPathComponent])
        for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where !known.contains(f.lastPathComponent) { try? FileManager.default.removeItem(at: f) }
    }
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
    static func free() -> Int64 {
        if let said = ProcessInfo.processInfo.environment["HARBOR_DEV_FREE"].flatMap(Int64.init) { return said }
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
    case refused(Int)
    case noRoom
    case network
    case disk

    var words: String {
        switch self {
        case .pieces: tr("This source can only be streamed, not downloaded. Pick another one.")
        case .noFilm, .refused: tr("Couldn't start this download. Try another source.")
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
