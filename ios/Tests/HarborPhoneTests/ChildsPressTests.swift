import Foundation
@testable import HarborKit
import Testing
@testable import HarborPhone

/// What a child presses, and what it was itself reminded of: its age decides, also where the page that knows it has still to be made.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ChildsPressTests {
    private let child = Profile(syncId: "c", name: "Mia", color: "#fff", isPrimary: false, kid: true, age: 7)

    /// TMDB, where tt5 is a show for its age and tt6 one that isn't.
    private let tmdb = Held(open: true) { url in
        if url.contains("/find/tt5") { return #"{"tv_results":[{"id":5}]}"# }
        if url.contains("/find/tt6") { return #"{"tv_results":[{"id":6}]}"# }
        for (id, rating) in [(5, "TV-Y"), (6, "TV-MA")] where url.contains("/tv/\(id)") {
            return #"{"id":\#(id),"first_air_date":"2001-01-01","genres":[],"content_ratings":{"results":[{"iso_3166_1":"US","rating":"\#(rating)"}]}}"#
        }
        return "{}"
    }

    private func app() -> AppModel {
        let app = AppModel()
        app.active = child
        app.go(.main)
        return app
    }
    private func session(_ app: AppModel) -> BrowseSession {
        BrowseSession(profile: child, profiles: [child], settings: nil, descriptors: [], tmdbKey: "key", watched: [], model: app, service: "http://127.0.0.1:1", http: tmdb)
    }
    private func titles(_ app: AppModel) -> [String] { app.pages.map { if case .title(let t) = $0.page { t.id } else { "" } } }

    @Test func aPressWaitsAndTheTitleOpens() async throws {
        let app = app()
        try await until { app.phase == .main }
        app.open(TitleRef(id: "tt5", type: "series", name: "x"))
        try await Task.sleep(for: .milliseconds(60))
        #expect(app.pages.isEmpty)
        app.browse = session(app)
        try await until { titles(app) == ["tt5"] }
        app.open(TitleRef(id: "tt6", type: "series", name: "x"))
        try await until { app.saying?.text == tr("That isn't for this profile.") }
        #expect(titles(app) == ["tt5"])
    }

    @Test func itsOwnNoticeOpensWhatItMaySee() async throws {
        let app = app()
        try await until { app.phase == .main }
        app.browse = session(app)
        func press(_ id: String, _ of: String?) throws { app.open(link: try #require(URL(string: SharedTitle(type: "series", id: id).address)), of: of) }
        try press("tt5", child.syncId)
        try await until { titles(app) == ["tt5"] }
        try press("tt6", child.syncId)
        try await until { app.saying?.text == tr("That isn't for this profile.") }
        // From outside, or somebody else's: none, whatever it is.
        try press("tt5", nil)
        try press("tt5", "p")
        try await Task.sleep(for: .milliseconds(200))
        #expect(titles(app) == ["tt5"] && app.linked == nil)
    }
}
