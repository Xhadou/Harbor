import HarborKit
import SwiftUI
import UIKit

/// Pictures without lettering, for where a title's name stands on top of its picture and would be there twice: a
/// poster where the picture is as wide as the phone, else a backdrop. What TMDB has is kept, so the next launch
/// shows it at once.
@MainActor
@Observable
final class Portraits {
    struct Picture: Equatable {
        var url: String?
        /// A standing picture; else a lying one.
        var tall: Bool
    }

    static let shared = Portraits(FileStore("portraits"))
    private struct Kept: Codable, Sendable { let id: String; let art: Textless }
    /// By title; empty where there is none, or none yet.
    private var found: [String: Textless]
    /// The oldest first.
    @ObservationIgnored private var kept: [Kept]
    @ObservationIgnored private var asked: [String: Task<Void, Never>] = [:]
    /// Couldn't be asked: worth another try.
    @ObservationIgnored private var unsure: Set<String> = []
    /// Came when the usual picture stood there already.
    @ObservationIgnored private var later: [String: Textless] = [:]
    @ObservationIgnored private let store: any Store
    @ObservationIgnored private let most: Int
    /// Changes wait a moment for the ones that come with them, and are written off the drawing thread, in their order.
    @ObservationIgnored private var unsaved: Task<Void, Never>?
    @ObservationIgnored private let writer = DispatchQueue(label: "app.harbor.portraits", qos: .utility)
    @ObservationIgnored private var leaving: (any NSObjectProtocol)?

    /// `most`: enough for a long while of changing pictures.
    init(_ store: any Store, most: Int = 400) {
        self.store = store; self.most = most
        kept = store.string("all").flatMap { try? JSONDecoder().decode([Kept].self, from: Data($0.utf8)) } ?? []
        found = Dictionary(kept.map { ($0.id, $0.art) }) { $1 }
        // TMDB may have some by now; the usual picture stands from the first frame all the same.
        unsure = Set(kept.filter(\.art.isEmpty).map(\.id))
        // Put away, the app may be ended without another word.
        leaving = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.flush() }
        }
    }

    isolated deinit { if let leaving { NotificationCenter.default.removeObserver(leaving) } }

    /// Nil until it is known which of the two it is: one doesn't turn into the other before anybody's eyes.
    func picture(_ t: TitleRef, _ session: BrowseSession?) -> Picture? {
        if let url = found[t.id]?.tall, !url.isEmpty { return Picture(url: url, tall: true) }
        return known(t.id, session) ? Picture(url: wide(t, session), tall: false) : nil
    }

    /// The lying one; nil until it is known.
    func wide(_ t: TitleRef, _ session: BrowseSession?) -> String? { wide(t.id, or: t.backdrop, session) }

    func wide(_ id: String, or usual: String?, _ session: BrowseSession?) -> String? {
        guard known(id, session) else { return nil }
        return found[id].flatMap { $0.wide.isEmpty ? nil : $0.wide } ?? usual
    }

    private func known(_ id: String, _ session: BrowseSession?) -> Bool { found[id] != nil || session?.hasKey == false }

    static func id(_ s: Saga) -> String { "saga:\(s.id)" }

    /// `unseen`: the title isn't on screen yet, so its picture may still become another.
    func look(for t: TitleRef, _ session: BrowseSession?, unseen: Bool = false) async {
        guard let session, session.hasKey else { return }
        let browsing = session.browsing
        await look(for: t.id, unseen: unseen) { await browsing.textless(of: t.id, type: t.type) }
    }

    func look(for s: Saga, _ session: BrowseSession?) async {
        guard let session, session.hasKey else { return }
        let browsing = session.browsing
        await look(for: Self.id(s), unseen: true) { await browsing.textless(saga: s.id) }
    }

    /// Back when it is known, or after `limit`: then the usual picture stands, and the answer is for the title's next time.
    func look(for id: String, unseen: Bool = false, within limit: Duration = .seconds(3), _ ask: @escaping @Sendable () async -> Textless?) async {
        if unseen, let art = later.removeValue(forKey: id) { found[id] = art }
        guard found[id] == nil || unsure.contains(id) else { return }
        if let had = asked[id] { return await had.value }
        let (over, end) = AsyncStream.makeStream(of: Never.self)
        let wait = Task { for await _ in over {} }
        asked[id] = wait
        let late = Task {
            guard (try? await Task.sleep(for: limit)) != nil else { return }
            if found[id] == nil { found[id] = Textless() }
            end.finish()
        }
        Task {
            take(id, await ask())
            late.cancel()
            asked[id] = nil
            end.finish()
        }
        await wait.value
    }

    private func take(_ id: String, _ art: Textless?) {
        if let art { unsure.remove(id); keep(id, art) } else { unsure.insert(id) }
        let art = art ?? Textless()
        if found[id] == nil { withAnimation(Motion.quick) { found[id] = art } } else if !art.isEmpty { later[id] = art }
    }

    /// This address leads to nothing any more: the usual picture stands in, and TMDB is asked again another time.
    func gone(_ url: String) {
        guard Reach.shared.on, let id = found.first(where: { $0.value.tall == url || $0.value.wide == url })?.key else { return }
        if found[id]?.tall == url { found[id]?.tall = "" } else { found[id]?.wide = "" }
        kept.removeAll { $0.id == id }
        save()
    }

    private func keep(_ id: String, _ art: Textless) {
        kept.removeAll { $0.id == id }
        kept.append(Kept(id: id, art: art))
        kept.removeFirst(max(0, kept.count - most))
        save()
    }

    private func save() {
        guard unsaved == nil else { return }
        unsaved = Task {
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            write()
        }
    }

    private func write() {
        unsaved = nil
        writer.async { [kept, store] in
            if let d = try? JSONEncoder().encode(kept) { store.set(String(decoding: d, as: UTF8.self), for: "all") }
        }
    }

    /// Everything is in the store when this is back.
    func flush() {
        if let waiting = unsaved {
            waiting.cancel()
            write()
        }
        writer.sync {}
    }
}

extension View {
    /// Finds out the picture without lettering of what is shown here (`Portraits.wide`).
    func seeksArt(of t: TitleRef?) -> some View { modifier(SeeksArt(title: t)) }
}

private struct SeeksArt: ViewModifier {
    let title: TitleRef?
    @Environment(AppModel.self) private var app
    private struct Asked: Equatable { var id: String?, keyed: Bool? }
    func body(content: Content) -> some View {
        content.task(id: Asked(id: title?.id, keyed: app.browse?.hasKey)) { if let title { await Portraits.shared.look(for: title, app.browse, unseen: true) } }
    }
}
