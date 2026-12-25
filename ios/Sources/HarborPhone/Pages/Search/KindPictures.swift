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
    let rules: String
    @ObservationIgnored private let key: String
    @ObservationIgnored private let find: (SearchKind) async throws -> [TitleRef]
    @ObservationIgnored private let art: (TitleRef) async throws -> Art?
    @ObservationIgnored private let image: (String) async -> CGImage?
    /// Asked already, and nothing came of it.
    @ObservationIgnored private var without: Set<String> = []
    /// Titles and pictures that didn't come when they were asked for, by the tile they were for.
    @ObservationIgnored private var missed: [String: Set<String>] = [:]
    @ObservationIgnored private var running = false
    /// So many of a kind are looked at for one that will do.
    static let tries = 8

    /// `rules`: everything that decides what may be seen. `find` gives a kind's titles, the best known first. `art` is nil
    /// where a title has no picture that will do, and fails where that couldn't be asked.
    init(rules: String, store: any Store, folder: URL, find: @escaping (SearchKind) async throws -> [TitleRef], art: @escaping (TitleRef) async throws -> Art?, image: @escaping (String) async -> CGImage?) {
        self.rules = rules; self.store = store; self.folder = folder; self.find = find; self.art = art; self.image = image
        key = SHA256.hash(data: Data(rules.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        chosen = Self.choice(key, store)
        chosen = chosen.filter(there)
    }

    private static func choice(_ key: String, _ store: any Store) -> [String: Chosen] {
        store.string(key).flatMap { try? JSONDecoder().decode([String: Chosen].self, from: Data($0.utf8)) } ?? [:]
    }

    private func there(_ c: (key: String, value: Chosen)) -> Bool { FileManager.default.fileExists(atPath: folder.appending(path: c.value.file).path(percentEncoded: false)) }

    /// Pictures of colours or titles no choice has any more, whoever's it is.
    private func tidy() {
        let used = Set(store.keys.flatMap { Self.choice($0, store).values.map(\.file) })
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where !used.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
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
        // Settings may have cleared them.
        let still = chosen.filter(there)
        if still != chosen { chosen = still }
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
        if !missing.isEmpty { tidy() }
    }

    private func choose(_ k: SearchKind, _ titles: [TitleRef]) async {
        let had = chosen[k.id]?.title, taken = Set(chosen.values.map(\.title)).subtracting([had].compactMap { $0 })
        let free = titles.filter { !taken.contains(Self.name($0)) }.prefix(Self.tries)
        var lying: [(TitleRef, Art)] = []
        do {
            // One that stands is shown as it was composed; a lying one has to be cut, and is taken where there is no other.
            for t in free.filter({ Self.name($0) == had }) + free.filter({ Self.name($0) != had }) {
                let a: Art?
                do { a = try await art(t) } catch { try giveUp(on: t.id, for: k); continue }
                try Task.checkCancellation()
                guard let a else { continue }
                if !a.whole { lying.append((t, a)) } else if try await take(k, t, a) { return }
            }
            for (t, a) in lying { if try await take(k, t, a) { return } }
            without.insert(k.id)
        } catch {
            // The best one couldn't be asked for: no lesser one is kept in its place, and the page asks again.
        }
    }

    /// What doesn't come a second time isn't there; the first time it is waited for, and nothing kept in its place.
    private func giveUp(on what: String, for k: SearchKind) throws {
        try Task.checkCancellation()
        if !Reach.shared.on || missed[k.id, default: []].insert(what).inserted { throw BrowseFailure.unreachable }
    }

    private func take(_ k: SearchKind, _ t: TitleRef, _ a: Art) async throws -> Bool {
        let mark = SHA256.hash(data: Data(a.url.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
        // Two films of a series can share one.
        guard !chosen.contains(where: { $0.key != k.id && $0.value.file.contains("-\(mark)-") }) else { return false }
        guard let p = await image(a.url) else { try giveUp(on: a.url, for: k); return false }
        try Task.checkCancellation()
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
    static func rules(_ session: BrowseSession, _ held: Set<Place>) -> String {
        let o = session.browsing.options
        return (["\(session.browsing.viewer)|\(session.hasKey)|\(o.hideAnime)|\(o.hideAdult)"] + held.map(\.rawValue).sorted()).joined(separator: "|")
    }

    /// What this profile may see just now decides; its titles come from the lists its tiles lead to.
    convenience init(_ session: BrowseSession, _ held: Set<Place>) {
        let browsing = session.browsing(held), extras = session.extras, keyed = session.hasKey, check = HeldCheck(held, browsing)
        self.init(rules: Self.rules(session, held), store: FileStore("kinds"), folder: AppPaths.caches.appending(path: "kind-pictures", directoryHint: .isDirectory),
                  find: { [weak session] k in
                      if let s = k.shows { return try await browsing.known(for: s, as: k.of).map(TitleRef.init) }
                      if case .list(.row(let place, let key, _)) = k.goes { return session?.feeds[place]?.rows.first { $0.key == key }?.items ?? [] }
                      guard case .kind(.awards) = k.goes else { return [] }
                      for a in await extras.lists.awards() where !a.isAnime {
                          let films = try await check.first(Prizes.most, of: await extras.history.summary(a).films.map(TitleRef.init))
                          if !films.isEmpty { return films }
                      }
                      return []
                  },
                  art: { t in
                      guard keyed else { return t.backdrop.map { Art(url: $0, whole: true) } }
                      guard let a = await browsing.textless(of: t.id, type: t.type) else { throw BrowseFailure.unreachable }
                      if a.isEmpty { return nil }
                      return a.tall.isEmpty ? Art(url: a.wide, whole: false) : Art(url: a.tall.replacingOccurrences(of: "/w1280/", with: "/w500/"), whole: true)
                  },
                  image: { await ImageCache.shared.image($0, pixels: 1280) })
    }
}
