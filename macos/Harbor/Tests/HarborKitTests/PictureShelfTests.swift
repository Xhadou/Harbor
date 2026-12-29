import Foundation
import HarborKit
import Testing

struct PictureShelfTests {
    private func folder() -> URL { FileManager.default.temporaryDirectory.appending(path: "shelf-\(UUID().uuidString)") }

    @Test func aFilmOpenedAgainHasItsPictures() async {
        let place = folder(), shelf = PictureShelf(place)
        defer { try? FileManager.default.removeItem(at: place) }
        let film = PictureShelf.name(title: "tt1", video: "tt1:1:2", duration: 1430.4)
        #expect(await shelf.pictures(of: film).isEmpty)
        await shelf.keep(Data([1, 2]), at: 15, of: film)
        await shelf.keep(Data([3]), at: 0, of: film)
        #expect(await PictureShelf(place).pictures(of: film) == [15: Data([1, 2]), 0: Data([3])])
        #expect(film == PictureShelf.name(title: "tt1", video: "tt1:1:2", duration: 1429.8))
        #expect(film != PictureShelf.name(title: "tt1", video: "tt1:1:2", duration: 1452))
    }

    @Test func theOldestFilmsGoFirst() async throws {
        let place = folder(), shelf = PictureShelf(place, most: 2)
        defer { try? FileManager.default.removeItem(at: place) }
        for (i, film) in ["a", "b"].enumerated() {
            await shelf.keep(Data([1]), at: 1, of: film)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: Double(i) * 10 - 100)], ofItemAtPath: place.appending(path: film).path)
        }
        // Looked at again, so it is no longer the oldest.
        _ = await shelf.pictures(of: "a")
        await shelf.keep(Data([1]), at: 1, of: "c")
        #expect(await shelf.pictures(of: "b").isEmpty)
        #expect(await shelf.pictures(of: "a").count == 1)
        #expect(await shelf.pictures(of: "c").count == 1)
    }

    @Test func picturesAreWantedRoundThePointerFirst() {
        #expect(PicturePlaces.near(100, pointed: true, within: 0...130) == [100, 120, 80, 60, 30])
        #expect(PicturePlaces.near(5, pointed: false, within: 0...1000) == [5, 15, 25, 35, 65, 95])
        #expect(PicturePlaces.nearest(to: 40, in: [0, 30, 90]) == 30)
        #expect(PicturePlaces.nearest(to: 40, in: []) == nil)
    }
}
