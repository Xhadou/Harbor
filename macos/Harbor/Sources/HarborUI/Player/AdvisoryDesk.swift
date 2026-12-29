import HarborKit
import Observation
import SwiftUI

/// What a film holds, said as it starts: the titles nobody wants to hear it of again, and whether this
/// Mac was asked about it (content-advisory-ignore.ts, onboarding.tsx).
@MainActor
@Observable
final class AdvisoryDesk {
    @ObservationIgnored private let store: Store
    @ObservationIgnored let advisories: Advisories
    private(set) var ignored: [String]

    private static let key = "harbor.advisory.ignored.v1"

    init(app: AppModel) {
        store = app.store
        advisories = Advisories(http: app.outside)
        ignored = store.string(Self.key).flatMap { try? JSON(parsing: $0) }?.array?.compactMap(\.string).filter { !$0.isEmpty } ?? []
    }

    var asked: Bool {
        get { store.string("advisory.asked") != nil }
        set { if newValue { store.set("1", for: "advisory.asked") } else { store.remove("advisory.asked") } }
    }

    func ignore(_ id: String) { if !ignored.contains(id) { keep(ignored + [id]) } }
    func restore() { keep([]) }

    private func keep(_ list: [String]) {
        ignored = list
        store.set(JSON.array(list.map(JSON.string)).serialized, for: Self.key)
    }
}

extension PlayerModel {
    /// The film's or the show's.
    var imdb: String? {
        [request.meta?.imdbId, request.title.id, request.videoId, app?.browse?.ids.imdb(request.title.id)].lazy
            .compactMap { $0?.firstMatch(of: /^tt\d+/).map { String($0.output) } }.first
    }
}
