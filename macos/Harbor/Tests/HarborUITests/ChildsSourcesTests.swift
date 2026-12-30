import Foundation
@testable import HarborKit
import Testing
#if os(iOS)
@testable import HarborPhone
#else
@testable import HarborUI
#endif

/// An addon may answer with nothing but a page to open in a browser. A child isn't offered one, however the sources are laid out.
@MainActor
struct ChildsSourcesTests {
    @Test(arguments: ["stremio", "modern", "condensed"])
    func aChildIsOfferedNoPageElsewhere(layout: String) async throws {
        let web = try await Loopback { _ in
            .text(#"{"streams":[{"name":"Film 1080p","title":"Film 2024 1080p WEB-DL","externalUrl":"https://example.com/1"},{"name":"Film 1080p","title":"Film 2024 1080p WEB-DL","url":"https://example.com/film.mkv"}]}"#, type: "application/json")
        }
        Household.ownFolder()
        let app = AppModel(environment: ["HARBOR_SERVICE_URL": web.origin, "HARBOR_DEV_OUTSIDE": web.origin, "HARBOR_DEV_LANGUAGE": "en"], store: MemoryStore(), secrets: MemoryStore())
        app.settings = ["pickerLayout": .string(layout)]
        app.addons = [Addon(base: web.origin, name: "A", resources: [.init(name: "stream", types: nil, prefixes: nil)], id: "a")]
        let film = SourcesRequest(title: TitleRef(id: "local:1", type: "movie", name: "Film"), videoId: "local:1"), desk = SourceDesk()
        await desk.run(film, model: app, partial: false)
        func shown(kid: Bool) -> [TableSource] {
            app.active = Profile(syncId: "p", name: "Mia", color: "#fff", isPrimary: false, kid: kid)
            let state = PickerState()
            state.refresh(desk, request: film, model: app, asked: true)
            return state.rows
        }
        let all = shown(kid: false), outside = all.first { $0.opensPage }, page = try #require(outside)
        #expect(all.count == 2)
        #expect(app.page(of: page)?.absoluteString == "https://example.com/1")
        #expect(shown(kid: true).map(\.opensPage) == [false])
        // Not even one that is still on the screen.
        #expect(app.page(of: page) == nil)
    }
}
