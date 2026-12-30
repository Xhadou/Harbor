import Foundation
@testable import HarborKit
import Testing
@testable import HarborUI

/// Harbor without a Stremio sign-in: an addon is never lost, and the keys find the sources on offer.
@MainActor
@Suite(.timeLimit(.minutes(2)))
struct OwnGroundTests {
    private let found: JSON.Object = ["transportUrl": "https://a.example/manifest.json", "manifest": ["id": "a", "name": "A", "types": ["movie"], "resources": ["stream"]]]

    @Test func anAddonTheAccountCantTakeStaysHere() async throws {
        let secrets = MemoryStore()
        let app = AppModel(environment: ["HARBOR_SERVICE_URL": "http://127.0.0.1:9", "HARBOR_DEV_OUTSIDE": "http://127.0.0.1:9", "HARBOR_DEV_LANGUAGE": "en"], store: MemoryStore(), secrets: secrets)
        app.active = Profile(syncId: "me", name: "Sam", color: "#888888", isPrimary: true, kid: false)
        let desk = app.extras.addons
        #expect(await desk.apply(found, managed: nil) == .here)
        #expect(desk.all.map(AddonManager.nameOf) == ["A"])
        // Read again it is there once, and Home has it too.
        await app.readShelf()
        #expect(desk.all.map(AddonManager.nameOf) == ["A"])
        let shelf = try #require(await app.addonShelf()), me = try #require(app.active)
        #expect(!shelf.stremio)
        #expect(await app.withThoseHere(shelf, me).map(AddonManager.nameOf) == ["A"])
        desk.remove(found)
        #expect(desk.all.isEmpty && DeviceAddons.list(secrets, "me").isEmpty)
    }

    @Test func theKeysGoThroughTheOffersToTheField() {
        #expect(AddSourcePage.next(nil, by: 2, of: 5) == 0)
        #expect(AddSourcePage.next(0, by: 1, of: 5) == 1)
        #expect(AddSourcePage.next(1, by: 2, of: 5) == 3)
        #expect(AddSourcePage.next(3, by: 2, of: 5) == nil)
        #expect(AddSourcePage.next(4, by: 1, of: 5) == 4)
        #expect(AddSourcePage.next(1, by: -2, of: 5) == 1)
        #expect(AddSourcePage.next(nil, by: 2, of: 0) == nil)
    }
}
