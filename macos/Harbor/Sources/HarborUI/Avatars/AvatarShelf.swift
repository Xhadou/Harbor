import AppKit
import HarborKit
import SwiftUI
import UniformTypeIdentifiers

/// The avatar packs brought in on this Mac (lib/avatars/packs.ts): each a folder with its pictures and what they
/// are called. They stay here; a profile that wears one has its own copy.
@MainActor @Observable
final class AvatarShelf {
    static let shared = AvatarShelf()
    nonisolated static let uploads = "uploads"

    struct Item: Codable, Hashable, Identifiable, Sendable { let id: String; var name: String; var file: String }
    struct Pack: Codable, Hashable, Identifiable, Sendable { let id: String; var name: String; var made: Int; var items: [Item] }
    /// Pictures on their way in, each group into the set of its name, or with the uploads.
    struct Group: Sendable { var set: String?; var items: [(name: String, data: Data)] }

    private(set) var packs: [Pack] = []
    private var pictures: [String: NSImage] = [:]
    @ObservationIgnored private var wasRead = false

    private nonisolated static var home: URL { AppPaths.support.appending(path: "avatar-packs") }
    private nonisolated static func folder(_ id: String) -> URL { home.appending(path: id.filter { $0.isLetter || $0.isNumber || "-_".contains($0) }) }

    func read() async {
        guard !wasRead else { return }
        wasRead = true
        let found = await Task.detached {
            ((try? FileManager.default.contentsOfDirectory(at: Self.home, includingPropertiesForKeys: nil)) ?? [])
                .compactMap { try? JSONDecoder().decode(Pack.self, from: Data(contentsOf: $0.appending(path: "pack.json"))) }
        }.value
        packs = Self.sorted(found)
    }

    private static func sorted(_ all: [Pack]) -> [Pack] {
        all.sorted { a, b in a.id == uploads ? b.id != uploads : b.id == uploads ? false : a.made < b.made }
    }

    static func file(_ item: Item, of pack: String) -> URL { folder(pack).appending(path: item.file) }

    func image(_ item: Item, of pack: String) -> NSImage? {
        if let known = pictures[item.id] { return known }
        guard let image = (try? Data(contentsOf: Self.file(item, of: pack))).flatMap(NSImage.init(data:)) else { return nil }
        // Not while a view draws.
        Task { pictures[item.id] = image }
        return image
    }

    /// Puts them after what is there; how many went in.
    func add(_ id: String, _ name: String, _ new: [(name: String, data: Data)]) -> Int {
        guard !new.isEmpty else { return 0 }
        var pack = packs.first { $0.id == id } ?? Pack(id: id, name: name, made: nowMs(), items: [])
        let stamp = String(nowMs(), radix: 36), folder = Self.folder(id)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (i, one) in new.enumerated() {
                let item = Item(id: "\(id)_\(stamp)_\(i)", name: one.name, file: "\(stamp)_\(i).img")
                try one.data.write(to: folder.appending(path: item.file), options: .atomic)
                pack.items.append(item)
            }
            try keep(pack)
        } catch { return 0 }
        return new.count
    }

    private func keep(_ pack: Pack) throws {
        try JSONEncoder().encode(pack).write(to: Self.folder(pack.id).appending(path: "pack.json"), options: .atomic)
        withAnimation(Motion.quick) { packs = Self.sorted(packs.filter { $0.id != pack.id } + [pack]) }
    }

    func remove(_ item: Item, of id: String) {
        guard var pack = packs.first(where: { $0.id == id }) else { return }
        pack.items.removeAll { $0.id == item.id }
        if pack.items.isEmpty { return remove(pack: id) }
        guard (try? keep(pack)) != nil else { return }
        pictures[item.id] = nil
        try? FileManager.default.removeItem(at: Self.file(item, of: id))
    }

    func remove(pack id: String) {
        guard let pack = packs.first(where: { $0.id == id }) else { return }
        withAnimation(Motion.quick) { packs.removeAll { $0.id == id } }
        for i in pack.items { pictures[i.id] = nil }
        try? FileManager.default.removeItem(at: Self.folder(id))
    }

    /// The set as a file for others.
    func text(_ id: String) async -> String? {
        guard let pack = packs.first(where: { $0.id == id }) else { return nil }
        return await Task.detached {
            AvatarPackFile.text(pack.name, pack.items.compactMap { i in
                guard let data = try? Data(contentsOf: Self.folder(id).appending(path: i.file)) else { return nil }
                return (i.name, data.starts(with: Array("GIF8".utf8)) ? "image/gif" : "image/png", data)
            })
        }.value
    }
}

/// Bringing pictures in, and how far it is (use-avatar-import.ts).
@MainActor @Observable
final class AvatarImport {
    private(set) var working: (done: Int, total: Int)?
    private(set) var flash: Set<String> = []
    var badge = 0
    var problem: String?
    @ObservationIgnored private var fading: Task<Void, Never>?
    private let shelf = AvatarShelf.shared

    nonisolated static let types: [UTType] = [.png, .jpeg, .webP, .gif, .heic, .bmp, .tiff, UTType("public.avif")].compactMap(\.self)

    /// `set`: the first folder inside the one picked that a picture lies in.
    struct Entry: Sendable { let file: URL; var set: String? }

    nonisolated private static func picture(_ url: URL) -> Bool { UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true && url.pathExtension.lowercased() != "svg" }

    /// The pictures of what was picked or dropped: files, and folders with their sets.
    nonisolated static func entries(_ urls: [URL]) -> [Entry] {
        var out: [Entry] = []
        for url in urls {
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else {
                if picture(url) { out.append(Entry(file: url)) }
                continue
            }
            let depth = url.standardizedFileURL.pathComponents.count
            let all = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants])
            for case let file as URL in all ?? .init() where picture(file) {
                let parts = file.standardizedFileURL.pathComponents
                out.append(Entry(file: file, set: parts.count > depth + 1 ? parts[depth] : nil))
            }
        }
        return Array(out.sorted { $0.file.path < $1.file.path }.prefix(AvatarPackFile.most))
    }

    func take(_ urls: [URL], in section: String) async {
        guard working == nil else { return }
        let entries = await Task.detached { Self.entries(urls) }.value
        guard !entries.isEmpty else { return }
        problem = nil
        let made = await work(entries.count) { i in
            let e = entries[i]
            guard let data = try? Data(contentsOf: e.file), let small = Pictures.avatar(data, most: 256) else { return nil }
            return (e.set, AvatarPackFile.label(e.file.lastPathComponent, i), small)
        }
        put(made, in: section)
    }

    func take(pack url: URL, in section: String) async {
        guard working == nil else { return }
        problem = nil
        do {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { problem = tr("That pack could not be imported."); return }
            let pack = try AvatarPackFile(parsing: text), folder = url.deletingLastPathComponent()
            let all = pack.groups.flatMap { g in g.items.map { (g.name ?? pack.name, $0) } }, some = Array(all.prefix(AvatarPackFile.most))
            let made = await work(some.count) { i in
                let (set, item) = some[i]
                guard let data = await Self.load(item, beside: folder), let small = Pictures.avatar(data, most: 256) else { return nil }
                return (set, item.label(i), small)
            }
            guard !made.isEmpty else { problem = tr("None of the images in that pack could be loaded."); return }
            put(made, in: section)
            let missing = all.count - made.count
            if missing > 0 { problem = tr("{n} images in that pack could not be loaded.", ["n": missing]) }
        } catch { problem = tr(error.words) }
    }

    nonisolated private static func load(_ item: AvatarPackFile.Item, beside folder: URL) async -> Data? {
        if let text = item.data ?? item.url {
            if let here = AvatarPackFile.inline(text) { return here }
            guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased()),
                  let (data, answer) = try? await CountedSession.shared.data(for: URLRequest(url: url, timeoutInterval: 20)),
                  (answer as? HTTPURLResponse)?.statusCode == 200, data.count < 20_000_000 else { return nil }
            return data
        }
        return item.file.flatMap { AvatarPackFile.place($0, beside: folder) }.flatMap { try? Data(contentsOf: $0) }
    }

    /// Four at a time, kept in their order.
    private func work(_ total: Int, _ one: @escaping @Sendable (Int) async -> (String?, String, Data)?) async -> [(String?, String, Data)] {
        withAnimation(Motion.quick) { working = (0, total) }
        var out: [Int: (String?, String, Data)] = [:]
        await withTaskGroup(of: (Int, (String?, String, Data)?).self) { group in
            var next = 0
            func more() { if next < total { let i = next; next += 1; group.addTask { (i, await one(i)) } } }
            for _ in 0..<4 { more() }
            for await (i, made) in group {
                out[i] = made
                working?.done += 1
                more()
            }
        }
        withAnimation(Motion.quick) { working = nil }
        return out.sorted { $0.key < $1.key }.map(\.value)
    }

    private func put(_ made: [(String?, String, Data)], in section: String) {
        var order: [String?] = [], sets: [String?: [(name: String, data: Data)]] = [:]
        for (set, name, data) in made {
            if sets[set] == nil { order.append(set) }
            sets[set, default: []].append((name, data))
        }
        var touched: Set<String> = []
        for set in order {
            let id = set.map(AvatarPackFile.setId) ?? AvatarShelf.uploads, n = shelf.add(id, set ?? tr("Uploads"), sets[set] ?? [])
            if n > 0 { touched.insert(id) }
            if set == nil, section != AvatarShelf.uploads { badge += n }
        }
        fading?.cancel()
        withAnimation(Motion.quick) { flash = touched }
        fading = Task {
            try? await Task.sleep(for: .milliseconds(1400))
            if !Task.isCancelled { withAnimation(Motion.liftOut) { flash = [] } }
        }
    }
}
