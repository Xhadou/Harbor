import AppKit
import SwiftUI
import Testing
@testable import HarborKit
@testable import HarborUI

@MainActor
@Suite struct WhoPlacesTests {
    private func app() -> AppModel {
        let home = Household(), store = MemoryStore(), secrets = MemoryStore()
        home.signIn(store, secrets)
        return AppModel(environment: ["HARBOR_SERVICE_URL": "http://127.0.0.1:9", "HARBOR_DEV_OUTSIDE": "http://127.0.0.1:9", "HARBOR_DEV_LANGUAGE": "en"], store: store, secrets: secrets)
    }

    /// Back from the PIN a picture flies to the first place its tile names, so that has to be where the tile stays.
    @Test(arguments: [CGSize(width: 1440, height: 900), CGSize(width: 1000, height: 420)]) func aPictureFliesStraightToItsTile(_ size: CGSize) throws {
        let model = app(), places = WhoPlaces(), one = try #require(model.profiles.first)
        var told: [CGRect] = []
        let list = WhoList(model: model, places: places, flying: one.syncId, waits: false, pick: { _ in }, add: {}, landed: { if $0 == one.syncId { told.append($1) } })
        let host = NSHostingView(rootView: list.coordinateSpace(.pages).frame(width: size.width, height: size.height))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.alphaValue = 0
        window.setFrameOrigin(CGPoint(x: -9000, y: -9000))
        window.orderBack(nil)
        defer { window.contentView = nil; window.close() }
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.5)
        let first = try #require(told.first), stays = try #require(places.at[one.syncId])
        #expect(abs(first.midX - stays.midX) < 1 && abs(first.midY - stays.midY) < 1, "flew to \(first), stands at \(stays)")
    }
}
