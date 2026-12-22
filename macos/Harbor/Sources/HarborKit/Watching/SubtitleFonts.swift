import CoreText
import Foundation

/// The viewer's own subtitle fonts (settings `customFonts`; fonts.rs). They lie in one folder for all
/// profiles, by the released app's names, and are made known to this process: that is where both the
/// preview and mpv, which asks the system for a font, find them. WOFF files work here as well.
public struct SubtitleFonts: Sendable {
    public static let field = "customFonts"
    public static let maxBytes = 4 * 1024 * 1024
    static let formats = ["ttf": "truetype", "otf": "opentype", "woff": "woff", "woff2": "woff2"]
    static let prefix = "harbor-custom-"

    public enum Refused: Error, Equatable {
        case tooLarge(mb: String), unsupported(String), unreadable
    }

    public struct Font: Identifiable, Hashable, Sendable {
        public let id: String
        public let name: String
        /// How `subFontFamily` names it.
        public var value: String { "custom:\(id)" }
    }

    let folder: URL

    public init(folder: URL) { self.folder = folder }

    public static func listed(_ settings: JSON.Object?) -> [Font] {
        (settings?.array(field) ?? []).compactMap { f in
            guard let id = f["id"]?.string, let name = f["name"]?.string ?? f["family"]?.string else { return nil }
            return Font(id: id, name: name)
        }
    }

    /// The id goes into a file's name.
    static func safe(_ id: String) -> Bool { id.wholeMatch(of: /[A-Za-z0-9_-]{1,64}/) != nil }

    static func id(ofFile name: String) -> String? {
        guard name.hasPrefix(prefix), let dot = name.lastIndex(of: "."), ["ttf", "otf", "ttc", "woff", "woff2"].contains(name[name.index(after: dot)...]) else { return nil }
        let id = String(name[name.index(name.startIndex, offsetBy: prefix.count)..<dot])
        return safe(id) ? id : nil
    }

    private var files: [(id: String, url: URL)] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).compactMap { u in
            Self.id(ofFile: u.lastPathComponent).map { ($0, u) }
        }
    }

    /// The ids that have a file which can be drawn from.
    public var usable: Set<String> { Set(files.filter { Self.family($0.url) != nil }.map(\.id)) }

    /// Makes the fonts already kept known; one that is known stays so.
    public func register() {
        for f in files { CTFontManagerRegisterFontsForURL(f.url as CFURL, .process, nil) }
    }

    static func family(_ file: URL) -> String? {
        let all = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor]
        return all?.first.flatMap { CTFontDescriptorCopyAttribute($0, kCTFontFamilyNameAttribute) as? String }
    }

    /// Keeps a copy of a font file. The entry for `customFonts`, in the released app's shape.
    public func add(_ file: URL, count: Int = 0, now: Int = nowMs()) throws(Refused) -> JSON.Object {
        let ext = file.pathExtension.lowercased()
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize else { throw .unreadable }
        guard size <= Self.maxBytes else { throw .tooLarge(mb: JS.toFixed(Double(size) / 1_048_576, 1)) }
        guard let format = Self.formats[ext] else { throw .unsupported(ext) }
        guard let family = Self.family(file) else { throw .unreadable }
        let tail = String((0..<4).map { _ in "0123456789abcdefghijklmnopqrstuvwxyz".randomElement()! })
        let id = String(now, radix: 36) + "-" + tail, to = folder.appending(path: "\(Self.prefix)\(id).\(ext)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(contentsOf: file).write(to: to, options: .atomic)
        } catch { throw .unreadable }
        CTFontManagerRegisterFontsForURL(to as CFURL, .process, nil)
        let name = file.deletingPathExtension().lastPathComponent
        return ["id": .string(id), "name": .string(name.isEmpty ? "Custom \(count + 1)" : name), "family": .string(family), "format": .string(format)]
    }

    public func remove(_ id: String) {
        for f in files where f.id == id {
            CTFontManagerUnregisterFontsForURL(f.url as CFURL, .process, nil)
            try? FileManager.default.removeItem(at: f.url)
        }
    }

    /// Copies what another app of ours kept, leaving what is here; how many were taken.
    func take(from old: URL) -> Int {
        guard old.standardizedFileURL != folder.standardizedFileURL else { return 0 }
        let have = Set(files.map(\.id))
        return SubtitleFonts(folder: old).files.count { f in
            guard !have.contains(f.id), (try? f.url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map({ $0 <= 32 * 1_048_576 }) == true else { return false }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return (try? FileManager.default.copyItem(at: f.url, to: folder.appending(path: f.url.lastPathComponent))) != nil
        }
    }
}
