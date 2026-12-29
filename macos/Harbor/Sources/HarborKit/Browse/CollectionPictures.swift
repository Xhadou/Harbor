import CryptoKit
import Foundation

/// The pictures people chose for their collections, as files beside them. An iPhone keeps no stored value over 4 MB:
/// it says it did, and the next start finds nothing. Ten collections with their pictures in them are more than that.
/// What is stored of a picture is its file's name; whoever reads a collection gets the file's address. One from before
/// is read as it is, and becomes a file when the collections are next written.
public struct CollectionPictures: Sendable {
    /// What iOS refuses is 4 MB; well below it.
    static let mostStored = 3_500_000
    static let mark = "harbor-picture:"
    private static let fields = ["coverImage", "bgImage"]
    private let folder: URL

    public init(_ folder: URL) { self.folder = folder }

    /// The collection as it is read.
    func shown(_ c: JSON) -> JSON {
        change(c) { $0.hasPrefix(Self.mark) ? file(String($0.dropFirst(Self.mark.count))).absoluteString : $0 }
    }

    /// The collection as it is stored.
    func kept(_ c: JSON) throws(MyCollections.Failure) -> JSON {
        var failed = false
        let out = change(c) { v in
            if v.hasPrefix("data:") {
                guard let comma = v.range(of: ";base64,"), let d = Data(base64Encoded: String(v[comma.upperBound...])) else { return v }
                if let n = write(d) { return Self.mark + n }
                failed = true
                return v
            }
            guard v.hasPrefix("file:"), let u = URL(string: v) else { return v }
            // The app's folder has another name after an update; the file has not.
            return Self.mark + u.lastPathComponent
        }
        if failed { throw .unsaved }
        return out
    }

    private func change(_ c: JSON, _ to: (String) -> String) -> JSON {
        guard var o = c.object else { return c }
        for f in Self.fields { if let v = o.string(f) { o[f] = .string(to(v)) } }
        return .object(o)
    }

    private func file(_ name: String) -> URL { folder.appending(path: name) }

    /// By what is in it, so the same picture is one file. Written anew each time: `tidy` goes by its day.
    private func write(_ d: Data) -> String? {
        let name = SHA256.hash(data: d).prefix(16).map { String(format: "%02x", $0) }.joined() + ".jpg"
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try d.write(to: file(name), options: .atomic)
            return name
        } catch { return nil }
    }

    /// Takes away the pictures no collection has any more. One of the last day stays: a deleted collection may still be
    /// brought back, and a new one is just being written.
    public func tidy(_ store: Store, now: Date = .now) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        guard !names.isEmpty else { return }
        let kept = store.keys.filter { $0.hasPrefix("harbor.collections.") }.compactMap(store.string)
        for n in names where !kept.contains(where: { $0.contains(n) }) {
            let day = (try? FileManager.default.attributesOfItem(atPath: file(n).path(percentEncoded: false)))?[.modificationDate] as? Date
            if let day, now.timeIntervalSince(day) > 86_400 { try? FileManager.default.removeItem(at: file(n)) }
        }
    }
}
