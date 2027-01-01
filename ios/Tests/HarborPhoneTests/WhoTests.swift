import CoreGraphics
import Foundation
@testable import HarborKit
import SwiftUI
import Synchronization
import Testing
import UIKit
@testable import HarborPhone

@MainActor
struct WhoTests {
    private let app = AppModel()
    private func profile(_ name: String, main: Bool = false, kid: Bool = false) -> Profile { Profile(syncId: "t_\(UUID().uuidString)", name: name, color: "#60a5fa", isPrimary: main, kid: kid) }

    // MARK: Who stands in front

    @Test func theOneOnLastStandsInFront() {
        let all = [profile("One"), profile("Two", main: true), profile("Three")]
        app.takeProfiles(all)
        WhoPrompt(app.store).chose(all[2].syncId)
        #expect(WhoOrder.front(app)?.name == "Three")
    }

    @Test func atFirstItIsTheAccountsOwn() {
        #expect(WhoOrder.front([profile("One"), profile("Two", main: true)], last: nil)?.name == "Two")
        #expect(WhoOrder.front([profile("One"), profile("Two")], last: nil)?.name == "One")
        #expect(WhoOrder.front([], last: nil) == nil)
    }

    @Test func aDeletedOneMakesRoom() {
        let gone = profile("Gone"), me = profile("Me", main: true)
        app.takeProfiles([profile("One"), me])
        WhoPrompt(app.store).chose(gone.syncId)
        #expect(WhoOrder.front(app)?.syncId == me.syncId)
        #expect(WhoOrder.front(app.profiles, last: gone)?.syncId == me.syncId)
    }

    /// A child its parent's PIN holds was on last: it stands in front, and leads to nobody else without that PIN.
    @Test func aHeldChildStandsInFrontAndHoldsTheOthers() {
        let me = profile("Me", main: true), child = profile("Child", kid: true)
        app.pins.set(PinStore.parent(child.syncId), "1234")
        app.takeProfiles([me, child])
        WhoPrompt(app.store).chose(child.syncId)
        #expect(WhoOrder.front(app)?.syncId == child.syncId)
        #expect(app.asksParent(before: me) && !app.asksParent(before: child))
        app.choose(me)
        #expect(app.active == nil)
    }

    // MARK: The way into Home

    /// It leaves the face as the face, and ends with every corner well inside, clear of its soft edge.
    @Test func theDoorGoesFromTheFaceToPastTheWholeScreen() {
        let face = CGRect(x: 35, y: 320, width: 62, height: 62), room = CGSize(width: 402, height: 874)
        #expect(Door.circle(face, room, 0) == face)
        let all = Door.circle(face, room, 1)
        for x in [0, room.width] { for y in [0, room.height] { #expect(hypot(x - all.midX, y - all.midY) + 72 <= all.width / 2) } }
        let half = Door.circle(face, room, 0.5)
        #expect(half.width == half.height && half.midX == face.midX && half.midY == face.midY)
    }

    // MARK: Its colours

    /// A web picture that didn't come leaves the colour alone, and is asked for again; what is made is kept till the page goes.
    @Test func aPictureThatFailedOnceIsAskedForAgain() async throws {
        let red = try picture { $0.setFillColor(.init(red: 0.9, green: 0, blue: 0, alpha: 1)); $0.fill(CGRect(x: 0, y: 0, width: 200, height: 200)) }
        let png = try #require(UIImage(cgImage: red).pngData()), works = Mutex(false)
        let web = try await Loopback { _ in works.withLock { $0 } ? .init(headers: ["Content-Type": "image/png"], body: png) : .text("", status: 503) }
        var me = profile("Me", main: true)
        me.avatar = "\(web.origin)/\(UUID().uuidString).png"
        let before = try dots(#require(await FaceWash.make(me, 3)))
        #expect(before[0].z > before[0].x)
        works.withLock { $0 = true }
        let after = try #require(await FaceWash.make(me, 3))
        #expect(try dots(after)[0].x > dots(after)[0].z)
        #expect(await FaceWash.make(me, 3) === after)
        FaceWash.keep(only: me)
        #expect(await FaceWash.make(me, 3) === after)
        FaceWash.keep(only: nil)
        #expect(await FaceWash.make(me, 3) !== after)
    }

    private func picture(_ paint: (CGContext) -> Void) throws -> CGImage {
        let c = try #require(CGContext(data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 800, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        paint(c)
        return try #require(c.makeImage())
    }
    private func dots(_ wash: CGImage) throws -> [SIMD3<Float>] {
        let data = try #require(wash.dataProvider?.data as Data?), step = wash.bitsPerPixel / 8
        return (0..<wash.width * wash.height).map { i in SIMD3(Float(data[i * step]), Float(data[i * step + 1]), Float(data[i * step + 2])) / 255 }
    }
    private let blue = Color(css: "#60a5fa").resolve(in: EnvironmentValues())

    @Test func whiteWordsCanBeReadOnAnyPicture() throws {
        let white = try picture { $0.setFillColor(.init(gray: 1, alpha: 1)); $0.fill(CGRect(x: 0, y: 0, width: 200, height: 200)) }
        let yellow = try picture { $0.setFillColor(.init(red: 1, green: 1, blue: 0, alpha: 1)); $0.fill(CGRect(x: 0, y: 0, width: 200, height: 90)) }
        for face in [white, yellow, nil] {
            let all = try dots(#require(FaceWash.colours(face, on: blue)))
            #expect(all.allSatisfy { 1.05 / (FaceWash.light($0) + 0.05) >= 7 })
        }
    }

    @Test func aLetterGivesItsColourAndAPictureWhereItsColoursAre() throws {
        let plain = try dots(#require(FaceWash.colours(nil, on: blue)))[0]
        #expect(plain.z > plain.x && plain.z > 0.2)
        // Red above, green below, as the picture has them.
        let two = try picture { $0.setFillColor(.init(red: 0.8, green: 0, blue: 0, alpha: 1)); $0.fill(CGRect(x: 0, y: 100, width: 200, height: 100)); $0.setFillColor(.init(red: 0, green: 0.6, blue: 0, alpha: 1)); $0.fill(CGRect(x: 0, y: 0, width: 200, height: 100)) }
        let all = try dots(#require(FaceWash.colours(two, on: blue)))
        #expect(all[0].x > all[0].y && all[all.count - 1].y > all[all.count - 1].x)
        // The one that stands there at once goes over into it unseen.
        let rough = try dots(#require(FaceWash.colours(two, on: blue, fine: false)))
        for (r, f) in [(rough[0], all[0]), (rough[rough.count - 1], all[all.count - 1])] { #expect(abs(r.x - f.x) < 0.03 && abs(r.y - f.y) < 0.03 && abs(r.z - f.z) < 0.03) }
    }
}
