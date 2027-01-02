import HarborKit
import SwiftUI

/// One line of My Library: a place in it, and how much there is.
struct LibraryLine: Equatable, Identifiable {
    enum Part: Hashable { case watchlist, downloads, collections, history, calendar, letterboxd }
    let part: Part
    /// Nil where a number would say nothing.
    let count: Int?
    var id: Part { part }

    /// Only the places the profile has (`AppModel.places`): one it hid or a PIN holds isn't counted either.
    static func lines(places: Set<Place>, saved: Int, downloads: Int, collections: Int, history: Int, news: Int, letterboxd: Bool = false) -> [LibraryLine] {
        [LibraryLine(part: .watchlist, count: saved),
         places.contains(.downloads) ? LibraryLine(part: .downloads, count: downloads) : nil,
         places.contains(.collections) ? LibraryLine(part: .collections, count: collections) : nil,
         LibraryLine(part: .history, count: history),
         places.contains(.calendar) ? LibraryLine(part: .calendar, count: news > 0 ? news : nil) : nil,
         letterboxd ? LibraryLine(part: .letterboxd, count: nil) : nil].compactMap { $0 }
    }
}

extension LibraryView {
    /// Something is left out.
    var isNarrowed: Bool { hideWatched || kind != .all }
    /// The same list with nothing left out.
    var everything: LibraryView { var v = self; v.kind = .all; v.hideWatched = false; return v }
}

/// Where a title's history is kept, and so where it is removed from.
enum HistoryPlace: Equatable {
    case stremio, harbor

    /// `own`: what the profile itself watched; the rest of the list is a tracker's. `stremio`: its watching is kept there.
    static func of(_ e: LibraryEntry, in own: [LibraryEntry], stremio: Bool) -> HistoryPlace? {
        guard own.contains(where: { $0.id == e.id }) else { return nil }
        if !stremio { return .harbor }
        return AnimeEntry(e.id) == nil ? .stremio : nil
    }
}

/// The library as it was last read, for a start without a connection: Stremio's is otherwise only there.
@MainActor
enum LibraryKeeper {
    private nonisolated static let store = FileStore("library")
    /// One after the other, off the main thread: a library of thousands is not written while a page moves.
    private nonisolated static let io = DispatchQueue(label: "library", qos: .utility)

    /// A child's is kept for its age: at another one, other titles may be seen.
    private static func key(_ p: Profile) -> String { p.syncId + (p.kid ? "-\(Viewer(p).kidAge ?? 0)" : "") }

    static func keep(_ l: ProfileLibrary, _ p: Profile) {
        let key = key(p)
        io.async { if let d = try? JSONEncoder().encode(l) { store.set(String(decoding: d, as: UTF8.self), for: key) } }
    }

    /// Of a profile that is gone, at every age it was kept for.
    nonisolated static func forget(_ id: String) {
        io.async { for k in store.keys where k == id || k.hasPrefix(id + "-") && k.dropFirst(id.count + 1).allSatisfy(\.isNumber) { store.remove(k) } }
    }

    /// Once all of that is on disk.
    static func settled() async { await withCheckedContinuation { c in io.async { c.resume() } } }

    static func stand(in s: BrowseSession) {
        guard s.libraryState != .ready, let kept = store.string(key(s.profile)).flatMap({ try? JSONDecoder().decode(ProfileLibrary.self, from: Data($0.utf8)) }) else { return }
        s.stand(in: kept)
    }
}

extension BrowseSession {
    /// The profile's own, with what its trackers have beside it.
    var savedEntries: [LibraryEntry] { marked(LibraryEntry.beside(library.saved, lists.onTrakt.compactMap(\.saved))) }
    var historyEntries: [LibraryEntry] { marked(LibraryEntry.beside(library.history, lists.history)) }

    /// A film marked as watched is that here too, whatever the entry itself knows of it.
    private func marked(_ all: [LibraryEntry]) -> [LibraryEntry] {
        all.map { e in var e = e; if !e.watched, isWatched(TitleRef(e.item)) { e.watched = true }; return e }
    }

    func dated(_ all: [LibraryEntry], by sort: LibrarySort) -> [LibraryEntry] {
        guard sort == .year else { return all }
        return all.map { e in var e = e; e.year = e.ids.lazy.compactMap { self.ids.year($0) }.first; return e }
    }
}

/// Keeps a page of the library's in step with where it is kept.
private struct ReadsLibrary: ViewModifier {
    let session: BrowseSession

    func body(content: Content) -> some View {
        content
            .task {
                LibraryKeeper.stand(in: session)
                await session.loadLibrary()
                await session.lists.connect()
                _ = await session.lists.readSaved()
                await session.lists.load(.history)
            }
            .onChange(of: session.library) { if session.libraryState == .ready { LibraryKeeper.keep(session.library, session.profile) } }
            .onChange(of: session.libraryState) { _, now in if now == .ready { LibraryKeeper.keep(session.library, session.profile) } }
    }
}
extension View { func readsLibrary(_ s: BrowseSession) -> some View { modifier(ReadsLibrary(session: s)) } }

/// The years titles came out in, for a sort by them: asked for once, a few at a time.
private struct LearnsYears: ViewModifier {
    let session: BrowseSession
    let entries: [LibraryEntry]
    let on: Bool
    @Binding var learnt: Int
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content.task(id: on) {
            guard on else { return }
            let missing = entries.filter { e in e.ids.allSatisfy { session.ids.year($0) == nil } }.map { TitleRef($0.item) }
            for start in stride(from: 0, to: missing.count, by: 6) {
                let got = await withTaskGroup(of: (String, Int?).self) { group in
                    for t in missing[start..<min(start + 6, missing.count)] { group.addTask { (t.id, (try? await app.meta(t))?.releaseInfo.flatMap { Int($0.prefix(4)) }) } }
                    var out: [String: Int] = [:]
                    for await (id, year) in group { out[id] = year }
                    return out
                }
                if Task.isCancelled { return }
                session.ids.keepYears(got)
                withAnimation(Motion.quick) { learnt += 1 }
            }
        }
    }
}
extension View {
    func learnsYears(_ s: BrowseSession, _ e: [LibraryEntry], on: Bool, _ learnt: Binding<Int>) -> some View { modifier(LearnsYears(session: s, entries: e, on: on, learnt: learnt)) }
}
