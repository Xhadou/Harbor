import HarborKit
import Observation
import SwiftUI

/// Titles other people's pages tell of, as this viewer would see them (use-profile-title.ts). Kept while the app runs.
@MainActor
@Observable
final class ToldTitles {
    static let shared = ToldTitles()
    private(set) var kept: [String: Browsing.FriendTitle] = [:]
    @ObservationIgnored private var order: [String] = []
    /// Another language, other pictures or another key: what is kept says nothing then.
    @ObservationIgnored private weak var from: BrowseSession?

    func look(_ id: String, _ session: BrowseSession) async {
        if from !== session { from = session; kept = [:]; order = [] }
        guard kept[id] == nil else { return }
        let found = await session.browsing.friendTitle(id) ?? .init()
        guard !Task.isCancelled, from === session, kept[id] == nil else { return }
        kept[id] = found
        order.append(id)
        if order.count > 300 { kept[order.removeFirst()] = nil }
    }
}

/// `known`: it stays as it is now.
struct Told { var name: String?; var poster: String?; var known: Bool }

/// Shows a title by what its page says, or by what TMDB has for this viewer once that is here.
struct ToldTitle<Content: View>: View {
    let model: AppModel
    let id: String?
    var kind: String?
    let name: String?
    let poster: String?
    @ViewBuilder let content: (Told) -> Content

    var body: some View {
        let id = Browsing.friendTitle(id, kind: kind), found = id.flatMap { ToldTitles.shared.kept[$0] }
        // The picture waits for its answer: one shown first and then changed for another is seen twice.
        content(Told(name: found?.name ?? name, poster: found?.poster ?? (id == nil || found != nil ? poster : nil), known: id == nil || found != nil))
            .task(id: id) { if let id, let b = model.browse { await ToldTitles.shared.look(id, b) } }
    }
}
