import Foundation

/// Where a download comes from, so far as it can be asked for again (downloads-store.ts keeps the
/// link; the torrent's own name is kept too, so one can go on after a restart).
public struct DownloadSource: Codable, Hashable, Sendable {
    public var url: String?
    public var infoHash: String?
    public var fileIdx: Double?
    public var fileMustInclude: String?
    public var trackers: [String]?
    public var filename: String?
    public var size: Double?
    public var addon: String
    /// The source wants headers. They stay in memory, so after a restart it has to be picked again.
    public var needsHeaders: Bool
    /// One of the profile's debrid services had it when it was picked.
    public var held: Bool?

    public init(_ s: AddonStream) {
        url = s.url
        infoHash = s.infoHash
        fileIdx = s.fileIdx
        fileMustInclude = s.fileMustInclude
        trackers = s.sources
        filename = s.behaviorHints?.filename ?? s.behaviorHints?.fileName
        size = s.behaviorHints?.videoSize
        addon = s.addonName
        needsHeaders = !StreamSetup.headers(of: s).isEmpty
    }

    public var stream: AddonStream {
        var s = AddonStream(addonId: "", addonName: addon)
        s.url = url
        s.infoHash = infoHash
        s.fileIdx = fileIdx
        s.fileMustInclude = fileMustInclude
        s.sources = trackers
        var hints = AddonStream.BehaviorHints()
        hints.filename = filename
        hints.videoSize = size
        s.behaviorHints = hints
        return s
    }

    public var key: String { infoHash.map { "\($0.lowercased()):\(fileIdx.map { String(Int($0)) } ?? "")" } ?? url ?? "" }
}

public struct DownloadItem: Codable, Hashable, Sendable, Identifiable {
    public enum Status: String, Codable, Sendable { case downloading, paused, done, error, canceled, interrupted }

    public var id: String
    public var titleId: String
    public var type: String
    public var name: String
    public var poster: String?
    public var background: String?
    public var logo: String?
    public var releaseInfo: String?
    public var genres: [String] = []
    public var videoId: String
    public var season: Int?
    public var episode: Int?
    public var episodeName: String?
    public var thumbnail: String?
    /// "1080p WEB-DL", as the list of sources called it.
    public var label: String?
    public var source: DownloadSource
    public var path: String
    public var status = Status.downloading
    public var received: Int64 = 0
    public var total: Int64?
    public var error: String?
    public var startedAt: Int
    /// When it was stopped by hand.
    public var canceledAt: Int?
    /// The release it is of, for the next episode's.
    public var release: ReleaseMark?
    /// The profile that saved it, where a list isn't one for all of them (the phone).
    public var owner: String?
    /// The profile that saved it, whoever sees it.
    public var savedBy: String?
    /// When that profile was first seen to have watched it since, in milliseconds.
    public var watchedAt: Int?
    /// It had watched it before it was saved; nil until that was looked up.
    public var seenBefore: Bool?
    /// It comes from this device or from the home network.
    public var atHome: Bool?

    public init(id: String, titleId: String, type: String, name: String, videoId: String, source: DownloadSource, path: String, startedAt: Int) {
        self.id = id; self.titleId = titleId; self.type = type; self.name = name; self.videoId = videoId
        self.source = source; self.path = path; self.startedAt = startedAt
    }

    public var file: URL { URL(filePath: path) }
    /// What an unfinished one is kept as.
    public var partPath: String { path + ".part" }
    public var active: Bool { status == .downloading || status == .paused }
    public var ratio: Double { status == .done ? 1 : total.map { $0 > 0 ? min(1, Double(received) / Double($0)) : 0 } ?? 0 }
    public var bytes: Int64 { total ?? received }
    /// Nil for one from before that was written down.
    public var saver: String? { savedBy ?? owner }

    /// As it stands when Harbor starts: nothing runs any more, and what was paused can go on only
    /// where its source can be asked for again.
    public var afterRestart: DownloadItem {
        var d = self
        if status == .downloading || (status == .paused && source.needsHeaders) { d.status = .interrupted }
        return d
    }
}

public enum DownloadFilter: String, CaseIterable, Sendable {
    case all, active, saved, issues, canceled

    /// Cancelled ones are kept for another try, out of the way of the rest.
    public func matches(_ d: DownloadItem) -> Bool {
        switch self {
        case .canceled: d.status == .canceled
        case .all: d.status != .canceled
        case .active: d.active
        case .saved: d.status == .done
        case .issues: d.status == .error || d.status == .interrupted
        }
    }
}

/// A film, or a show with its episodes.
public struct DownloadGroup: Identifiable, Hashable, Sendable {
    public var id: String
    public var show: Bool
    public var items: [DownloadItem]

    /// What runs first, then what failed, then what is there; the newest first within each.
    public static func of(_ items: [DownloadItem]) -> [DownloadGroup] {
        var out: [DownloadGroup] = []
        var shows: [String: Int] = [:]
        for d in items {
            guard d.season != nil else { out.append(.init(id: d.id, show: false, items: [d])); continue }
            if let i = shows[d.titleId] { out[i].items.append(d) } else {
                shows[d.titleId] = out.count
                out.append(.init(id: d.titleId, show: true, items: [d]))
            }
        }
        func rank(_ g: DownloadGroup) -> (Int, Int) { (g.items.map { Self.rank($0.status) }.min() ?? 3, -(g.items.map(\.startedAt).max() ?? 0)) }
        out.sort { rank($0) < rank($1) }
        for i in out.indices { out[i].items.sort { ($0.season ?? 0, $0.episode ?? 0, $0.startedAt) < ($1.season ?? 0, $1.episode ?? 0, $1.startedAt) } }
        return out
    }

    private static func rank(_ s: DownloadItem.Status) -> Int {
        switch s {
        case .downloading, .paused: 0
        case .error: 1
        case .done: 2
        case .canceled, .interrupted: 3
        }
    }
}

/// How much of everything under way is there, for the Dock; nil when nothing is (taskbar-progress.ts).
public struct DownloadProgress: Equatable, Sendable {
    public var paused: Bool
    /// Nil while no size is known.
    public var ratio: Double?

    public init(paused: Bool, ratio: Double?) { self.paused = paused; self.ratio = ratio }

    public static func of(_ items: [DownloadItem]) -> DownloadProgress? {
        let active = items.filter(\.active)
        guard !active.isEmpty else { return nil }
        let sized = active.filter { ($0.total ?? 0) > 0 }
        let total = sized.reduce(0) { $0 + ($1.total ?? 0) }
        return .init(paused: !active.contains { $0.status == .downloading },
                     ratio: sized.isEmpty ? nil : (Double(sized.reduce(0) { $0 + $1.received }) / Double(total) * 100).rounded() / 100)
    }
}

/// The name a download is saved under (filename.ts). Files are named in 255 UTF-16 units at the most, with every
/// letter taken apart into its marks: 180 letters of Latin are 180, of Korean up to 540.
public enum DownloadName {
    static let videos: Set<String> = ["mkv", "mp4", "webm", "avi", "mov", "ts", "m4v"]

    public static func clean(_ name: String) -> String {
        var s = String(name.unicodeScalars.filter { $0.value >= 0x20 && !"<>:\"/\\|?*".unicodeScalars.contains($0) })
        while let last = s.last, last == "." || last == " " { s.removeLast() }
        return String(s.trimmingCharacters(in: .whitespacesAndNewlines).prefix(180)).cut(to: longest)
    }
    static let longest = 255
    /// What is added to a name while its file comes.
    private static let part = ".part".utf16.count

    public static func ext(of source: DownloadSource) -> String {
        for name in [source.url.flatMap { URL(string: $0)?.path }, source.filename].compactMap(\.self) {
            let e = (name as NSString).pathExtension.lowercased()
            if videos.contains(e) { return e }
        }
        return "mkv"
    }

    /// An address that says by its name that it leads to a list of pieces (HLS, DASH): there is no file to save.
    public static func isInPieces(_ address: URL) -> Bool { ["m3u8", "m3u", "mpd"].contains(address.pathExtension.lowercased()) }

    public static func file(title: String, releaseInfo: String?, season: Int?, episode: Int?, label: String?, ext: String) -> String {
        let whole = clean(title).isEmpty ? "video" : clean(title)
        let quality = label.map { clean($0).split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(40) }.flatMap { $0.isEmpty ? nil : " [\($0)]" } ?? ""
        let rest = if let season, let episode { " - S\(two(season))E\(two(episode))\(quality).\(ext)" }
            else if let year = releaseInfo.map(clean), !year.isEmpty { " (\(year))\(quality).\(ext)" }
            else { "\(quality).\(ext)" }
        return whole.cut(to: longest - part - rest.units) + rest
    }

    private static func two(_ n: Int) -> String { n < 10 ? "0\(n)" : String(n) }

    /// The same name, or it with a number, that nothing has yet.
    public static func free(_ file: URL, taken: (URL) -> Bool) -> URL {
        guard taken(file) else { return file }
        let ext = file.pathExtension, stem = file.deletingPathExtension().lastPathComponent, folder = file.deletingLastPathComponent()
        for i in 2..<1000 {
            let rest = ext.isEmpty ? " (\(i))" : " (\(i)).\(ext)"
            let next = folder.appending(path: stem.cut(to: longest - part - rest.units) + rest)
            if !taken(next) { return next }
        }
        return file
    }
}

private extension String {
    /// As the file system counts it.
    var units: Int { decomposedStringWithCanonicalMapping.utf16.count }

    func cut(to most: Int) -> String {
        guard units > most else { return self }
        var s = self
        while s.units > most, !s.isEmpty { s.removeLast() }
        while s.last == " " || s.last == "." { s.removeLast() }
        return s
    }
}

/// Sizes and speeds as the Downloads page says them (downloads-format.ts).
public enum DownloadText {
    public static func size(_ n: Int64) -> String {
        guard n > 0 else { return "" }
        let v = Double(n)
        if v >= 1_073_741_824 { return String(format: "%.2f GB", v / 1_073_741_824) }
        if v >= 1_048_576 { return String(format: "%.0f MB", v / 1_048_576) }
        return String(format: "%.0f KB", v / 1024)
    }

    public static func speed(_ bps: Double) -> String {
        guard bps > 0 else { return "" }
        return bps >= 1_048_576 ? String(format: "%.1f MB/s", bps / 1_048_576) : String(format: "%.0f KB/s", bps / 1024)
    }

    public static func left(_ d: DownloadItem, speed: Double) -> String {
        guard speed > 0, let total = d.total, total > d.received else { return "" }
        let s = Double(total - d.received) / speed
        if s >= 3600 { return tr("{count}h left", ["count": Int((s / 3600).rounded())]) }
        if s >= 60 { return tr("{count}m left", ["count": Int((s / 60).rounded())]) }
        return tr("{count}s left", ["count": Int(s.rounded())])
    }
}

/// The active downloads folder and what is asked about it (downloadDir, downloadCreateFolders).
public struct DownloadSettings: Equatable, Sendable {
    public var folder: String?
    public var folderPerTitle: Bool

    public init(settings: JSON.Object?) {
        let dir = settings?.string("downloadDir")?.trimmingCharacters(in: .whitespaces) ?? ""
        folder = dir.isEmpty ? nil : dir
        folderPerTitle = settings?.bool("downloadCreateFolders") ?? false
    }
}
