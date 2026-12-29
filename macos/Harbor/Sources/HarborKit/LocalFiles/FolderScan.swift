import Foundation

/// The video files under a folder (local_lib.rs).
public struct FolderScan: Sendable {
    public struct Found: Hashable, Sendable {
        public var path: String
        public var filename: String
        public var size: Int
        public var subtitles: [String]
    }

    public enum Failure: Error { case noFolder }

    static let deepest = 8
    static let subtitleKinds: Set<String> = ["srt", "ass", "ssa", "vtt"]

    /// Links aren't followed, and what can't be read is passed over.
    public static func files(in folder: String, leastMB: Double) throws -> [Found] {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue,
              let walk = FileManager.default.enumerator(atPath: folder) else { throw Failure.noFolder }
        let least = Int(max(0, leastMB) * 1_048_576)
        var out: [Found] = [], beside: [String: [String]] = [:]
        while let below = walk.nextObject() as? String {
            try Task.checkCancellation()
            let about = walk.fileAttributes
            if walk.level >= deepest, about?[.type] as? FileAttributeType == .typeDirectory { walk.skipDescendants() }
            let name = (below as NSString).lastPathComponent
            // "._x.mkv" is what a Mac puts beside x.mkv on a foreign disk, not a film.
            guard FileName.videoKinds.contains((name as NSString).pathExtension.lowercased()), !name.hasPrefix("._"),
                  let about, about[.type] as? FileAttributeType == .typeRegular,
                  let size = (about[.size] as? NSNumber)?.intValue, size >= least else { continue }
            let path = (folder as NSString).appendingPathComponent(below), parent = (path as NSString).deletingLastPathComponent
            let names = beside[parent] ?? ((try? FileManager.default.contentsOfDirectory(atPath: parent)) ?? [])
            beside[parent] = names
            out.append(Found(path: path, filename: name, size: size, subtitles: subtitles(of: name, among: names).map { (parent as NSString).appendingPathComponent($0) }))
        }
        return out
    }

    /// A subtitle to load with a file, and what the rest of its name says: "en", "de.forced".
    public struct Sidecar: Hashable, Sendable {
        public var path: String
        public var title: String
        public var language: String?
    }

    /// What lies beside the video now, which may be more than when it was found.
    public static func sidecars(of path: String) -> [Sidecar] {
        let (folder, stem) = Beside.parts(path)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return subtitles(of: (path as NSString).lastPathComponent, among: names).map { name in
            let own = (name as NSString).deletingPathExtension
            let rest = own.lowercased().hasPrefix(stem.lowercased()) ? String(own.dropFirst(stem.count)).trimmingCharacters(in: CharacterSet(charactersIn: ".-_ ")) : own
            // "sdh" says who it is for; it is also some language's three letters.
            let code = rest.split { ".-_ ".contains($0) }.first.map { langKey(String($0)) }
            let known = code.flatMap { $0.count == 2 ? $0 : nil }
            return Sidecar(path: (folder as NSString).appendingPathComponent(name), title: rest.isEmpty ? name : rest, language: known)
        }
    }

    /// The subtitles beside a video: those with its name, or all of them where it is the only one.
    static func subtitles(of video: String, among names: [String]) -> [String] {
        func kind(_ n: String) -> String { (n as NSString).pathExtension.lowercased() }
        let all = names.filter { subtitleKinds.contains(kind($0)) && !$0.hasPrefix("._") }.sorted()
        if names.filter({ FileName.videoKinds.contains(kind($0)) && !$0.hasPrefix("._") }).count == 1 { return all }
        let stem = (video as NSString).deletingPathExtension.lowercased()
        return all.filter {
            let s = ($0 as NSString).deletingPathExtension.lowercased()
            guard s.hasPrefix(stem) else { return false }
            return s.count == stem.count || ".-_".contains(s.dropFirst(stem.count).first!)
        }
    }
}
