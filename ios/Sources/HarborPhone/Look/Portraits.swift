import HarborKit
import SwiftUI

/// Posters without lettering, for where a title's picture is as wide as the phone: its name stands over it in its
/// own lettering, and would be there twice. Which ones TMDB has is kept, so the next launch shows them at once.
@MainActor
@Observable
final class Portraits {
    struct Picture: Equatable {
        var url: String?
        /// A standing picture; else the title's usual lying one.
        var tall: Bool
    }

    static let shared = Portraits(FileStore("portraits"))
    /// By title; empty where there is none.
    private var found: [String: String]
    @ObservationIgnored private var asked: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private let store: any Store

    init(_ store: any Store) {
        self.store = store
        found = store.string("all").flatMap { try? JSONDecoder().decode([String: String].self, from: Data($0.utf8)) } ?? [:]
    }

    /// Nil until it is known which of the two it is: one doesn't turn into the other before anybody's eyes.
    func picture(_ t: TitleRef, _ session: BrowseSession?) -> Picture? {
        if let url = found[t.id] { return url.isEmpty ? Picture(url: t.backdrop, tall: false) : Picture(url: url, tall: true) }
        return session.map(\.hasKey) == false ? Picture(url: t.backdrop, tall: false) : nil
    }

    func look(for t: TitleRef, _ session: BrowseSession?) async {
        guard let session, session.hasKey, found[t.id] == nil else { return }
        let browsing = session.browsing
        await look(for: t.id) { await browsing.portrait(of: t.id, type: t.type) }
    }

    /// An answer that takes long is for the next time; until then the usual picture stands.
    func look(for id: String, within limit: Duration = .seconds(3), _ ask: @escaping @Sendable () async -> String?) async {
        if let had = asked[id] { return await had.value }
        let answer = Task { await ask() }
        let task = Task {
            let late = Task { if (try? await Task.sleep(for: limit)) != nil, found[id] == nil { found[id] = "" } }
            let url = await answer.value
            late.cancel()
            if found[id] == nil { withAnimation(Motion.quick) { found[id] = url ?? "" } }
            if let url, !url.isEmpty { keep(id, url) }
            asked[id] = nil
        }
        asked[id] = task
        await task.value
    }

    private func keep(_ id: String, _ url: String) {
        var all = found.filter { !$0.value.isEmpty }
        // Enough for a long while of changing pictures.
        if all.count > 400 { all = all.filter { _ in Bool.random() } }
        all[id] = url
        if let d = try? JSONEncoder().encode(all) { store.set(String(decoding: d, as: UTF8.self), for: "all") }
    }
}
