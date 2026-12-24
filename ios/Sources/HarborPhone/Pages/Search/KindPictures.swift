import CryptoKit
import HarborKit
import SwiftUI

/// The tiles' pictures: a title of each kind, no title twice, in the tile's two colours. Made once and kept as files,
/// and the same from then on: a page is known by its pictures. They are kept by what may be seen, not by whom, so two
/// profiles with the same rules share them and none leaves anything of its own behind.
@MainActor
@Observable
final class KindPictures {
    struct Chosen: Codable, Equatable { let title: String; let file: String }
    /// A picture without lettering, and whether it stands and so is shown whole.
    struct Art { let url: String; let whole: Bool }

    /// By the tile's id.
    private(set) var chosen: [String: Chosen]
    @ObservationIgnored private let store: any Store
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let key: String
    @ObservationIgnored private let find: (SearchKind) async throws -> [TitleRef]
    @ObservationIgnored private let art: (TitleRef) async -> Art?
    @ObservationIgnored private let image: (String) async -> CGImage?
    /// Asked already, and nothing came of it.
    @ObservationIgnored private var without: Set<String> = []
    @ObservationIgnored private var running = false
    /// So many of a kind are looked at for one that will do.
    static let tries = 8

    /// `rules`: everything that decides what may be seen. `find` gives a kind's titles, the best known first.
    init(rules: String, store: any Store, folder: URL, find: @escaping (SearchKind) async throws -> [TitleRef], art: @escaping (TitleRef) async -> Art?, image: @escaping (String) async -> CGImage?) {
        self.store = store; self.folder = folder; self.find = find; self.art = art; self.image = image
        key = SHA256.hash(data: Data(rules.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        let kept = store.string(key).flatMap { try? JSONDecoder().decode([String: Chosen].self, from: Data($0.utf8)) } ?? [:]
        chosen = kept.filter { FileManager.default.fileExists(atPath: folder.appending(path: $1.file).path(percentEncoded: false)) }
    }

    /// Where a tile's picture is; nil until there is one.
    func file(_ k: SearchKind) -> String? {
        guard let c = chosen[k.id], c.file.hasSuffix(Self.look(k)) else { return nil }
        return folder.appending(path: c.file).absoluteString
    }

    /// Other colours, or another way of laying them on, make another picture.
    private static func look(_ k: SearchKind) -> String { String(k.tones.deep, radix: 16) + String(k.tones.light, radix: 16) + "-1.jpg" }

    /// Finds what is missing, in the tiles' order, so that who has first choice of a title doesn't change.
    func fill(_ kinds: [SearchKind]) async {
        // Asked for other tiles meanwhile, the one before is on its way out.
        while running { guard (try? await Task.sleep(for: .milliseconds(30))) != nil else { return } }
        running = true
        defer { running = false }
        let missing = kinds.filter { file($0) == nil && !without.contains($0.id) }
        for from in stride(from: 0, to: missing.count, by: 6) {
            let some = Array(missing[from..<min(from + 6, missing.count)])
            // Asked for side by side, chosen one after the other.
            let lists = some.map { k in Task { try await find(k) } }
            for (k, list) in zip(some, lists) {
                let titles = try? await withTaskCancellationHandler { try await list.value } onCancel: { list.cancel() }
                guard !Task.isCancelled else { return lists.forEach { $0.cancel() } }
                guard let titles else { continue }
                await choose(k, titles)
                guard !Task.isCancelled else { return lists.forEach { $0.cancel() } }
            }
        }
    }

    private func choose(_ k: SearchKind, _ titles: [TitleRef]) async {
        let had = chosen[k.id]?.title, taken = Set(chosen.values.map(\.title)).subtracting([had].compactMap { $0 })
        let free = titles.filter { !taken.contains(Self.name($0)) }.prefix(Self.tries)
        var lying: [(TitleRef, Art)] = []
        // One that stands is shown as it was composed; a lying one has to be cut, and is taken where there is no other.
        for t in free.filter({ Self.name($0) == had }) + free.filter({ Self.name($0) != had }) {
            guard let a = await art(t), !Task.isCancelled else { continue }
            if !a.whole { lying.append((t, a)) } else if await take(k, t, a) { return }
        }
        for (t, a) in lying { if await take(k, t, a) { return } }
        if !Task.isCancelled, Reach.shared.on { without.insert(k.id) }
    }

    private func take(_ k: SearchKind, _ t: TitleRef, _ a: Art) async -> Bool {
        let mark = SHA256.hash(data: Data(a.url.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
        // Two films of a series can share one.
        guard !chosen.contains(where: { $0.key != k.id && $0.value.file.contains("-\(mark)-") }), let p = await image(a.url), !Task.isCancelled else { return false }
        let tones = k.tones, file = "\(k.id)-\(mark)-\(Self.look(k))", to = folder.appending(path: file)
        guard await Task.detached(priority: .userInitiated, operation: { Duotone.make(p, deep: tones.deep, light: tones.light).map { Self.write($0, to) } ?? false }).value else { return false }
        withAnimation(Motion.quick) { chosen[k.id] = Chosen(title: Self.name(t), file: file) }
        if let d = try? JSONEncoder().encode(chosen) { store.set(String(decoding: d, as: UTF8.self), for: key) }
        return true
    }

    /// The same film goes by TMDB's number in one list and by IMDb's in another; its name is the same in both.
    private static func name(_ t: TitleRef) -> String { t.name.lowercased() }

    nonisolated private static func write(_ i: CGImage, _ to: URL) -> Bool {
        try? FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let d = UIImage(cgImage: i).jpegData(compressionQuality: 0.86) else { return false }
        return (try? d.write(to: to, options: .atomic)) != nil
    }
}

extension KindPictures {
    /// What this profile may see decides; its films come from the lists its tiles lead to.
    convenience init(_ session: BrowseSession) {
        let browsing = session.browsing, extras = session.extras, o = browsing.options, keyed = session.hasKey
        self.init(rules: "\(browsing.viewer)|\(keyed)|\(o.hideAnime)|\(o.hideAdult)", store: FileStore("kinds"), folder: AppPaths.caches.appending(path: "kind-pictures", directoryHint: .isDirectory),
                  find: { [weak session] k in
                      if let s = k.shows { return try await browsing.known(for: s).map(TitleRef.init) }
                      if case .list(.row(let place, let key, _)) = k.goes { return session?.feeds[place]?.rows.first { $0.key == key }?.items ?? [] }
                      guard case .kind(.awards) = k.goes, let first = await extras.lists.awards().first(where: { !$0.isAnime }) else { return [] }
                      return await extras.history.summary(first).films.map(TitleRef.init)
                  },
                  art: { t in
                      guard keyed else { return t.backdrop.map { Art(url: $0, whole: true) } }
                      guard let a = await browsing.textless(of: t.id, type: t.type), !a.isEmpty else { return nil }
                      return a.tall.isEmpty ? Art(url: a.wide, whole: false) : Art(url: a.tall.replacingOccurrences(of: "/w1280/", with: "/w500/"), whole: true)
                  },
                  image: { await ImageCache.shared.image($0, pixels: 1280) })
    }
}
