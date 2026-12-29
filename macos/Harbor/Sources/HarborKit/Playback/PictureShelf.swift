import CryptoKit
import Foundation

/// The seek bar's pictures of the films watched last, kept on this device: a film opened again has
/// them at once. The oldest go first when there are too many.
public actor PictureShelf {
    let folder: URL
    let most: Int

    /// `most`: how many films it keeps, a few megabytes each.
    public init(_ folder: URL, most: Int = 60) { self.folder = folder; self.most = most }

    /// Another file of the same cut is as long to the second; another cut isn't, and its places differ.
    public static func name(title: String, video: String, duration: Double) -> String {
        SHA256.hash(data: Data("\(title)|\(video)|\(Int(duration.rounded()))".utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// What is there of a film, by the place each stands for.
    public func pictures(of film: String) -> [Int: Data] {
        let place = folder.appending(path: film), files = FileManager.default
        guard let names = try? files.contentsOfDirectory(atPath: place.path) else { return [:] }
        try? files.setAttributes([.modificationDate: Date()], ofItemAtPath: place.path)
        var out: [Int: Data] = [:]
        for name in names {
            if let at = Int(name.dropLast(4)), name.hasSuffix(".jpg"), let data = try? Data(contentsOf: place.appending(path: name)) { out[at] = data }
        }
        return out
    }

    public func keep(_ jpeg: Data, at place: Int, of film: String) {
        let own = folder.appending(path: film), files = FileManager.default
        if !files.fileExists(atPath: own.path) {
            try? files.createDirectory(at: own, withIntermediateDirectories: true)
            tidy()
        }
        try? jpeg.write(to: own.appending(path: "\(place).jpg"), options: .atomic)
    }

    private func tidy() {
        let files = FileManager.default
        guard let all = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]), all.count > most else { return }
        let dated = all.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
        for (old, _) in dated.sorted(by: { $0.1 < $1.1 }).prefix(all.count - most) { try? files.removeItem(at: old) }
    }
}

/// Where along the film pictures are wanted next.
public enum PicturePlaces {
    /// Round the pointer while it is on the bar, else ahead of the film and a little behind it.
    public static func near(_ at: Double, pointed: Bool, within range: ClosedRange<Double>) -> [Double] {
        (pointed ? [0, 20, -20, 40, -40, 70, -70, 100] : [0, 10, 20, 30, -10, 60, 90]).map { at + $0 }.filter(range.contains)
    }

    /// The nearest place there is a picture of.
    public static func nearest(to place: Int, in places: some Sequence<Int>) -> Int? { places.min { abs($0 - place) < abs($1 - place) } }
}
