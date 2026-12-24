import Foundation
import Testing
@testable import HarborKit

// Packs of pictures as files (pack-json.ts).
struct AvatarPacksTests {
    @Test func everyPictureIsThereOnce() throws {
        let ids = AvatarCatalogue.groups.flatMap { $0.items.map(\.id) }
        #expect(ids.count == 52 && Set(ids).count == 52 && AvatarCatalogue.whole.count == 35)
        let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../../public/avatars").standardized
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".webp") }.map { String($0.dropLast(5)) }
        #expect(Set(ids) == Set(files))
    }

    @Test func aPackIsRead() throws {
        let pack = try AvatarPackFile(parsing: """
        {"harborAvatarPack":1,"name":" Mine ","items":["a/one_two.png","  ","https://x.example/p%20q.webp?s=1",{"name":" Hero ","data":"data:image/png;base64,AAEC"},{"name":"none"},7],
         "sets":[{"name":" Cats ","items":["c.png"]},{"name":"Empty","items":[]},{"items":["d.png"]}]}
        """)
        #expect(pack.name == "Mine" && pack.groups.map(\.name) == [nil, "Cats", nil])
        #expect(pack.groups[0].items.enumerated().map { $1.label($0) } == ["one two", "p q", "Hero"])
        #expect(pack.groups[0].items[2].data.flatMap(AvatarPackFile.inline) == Data([0, 1, 2]))
    }

    @Test(arguments: [
        ("{", "That file is not valid JSON."), ("7", "That file is not an avatar pack."), ("{}", "Missing \"harborAvatarPack\": 1 at the top level."),
        (#"{"harborAvatarPack":"1"}"#, "Missing \"harborAvatarPack\": 1 at the top level."), (#"{"harborAvatarPack":2,"items":["a.png"]}"#, "This pack needs a newer version of Harbor."),
        (#"{"harborAvatarPack":1,"items":[]}"#, "This pack has no images in it."),
    ])
    func whatIsWrongIsSaid(_ text: String, _ words: String) {
        #expect(throws: AvatarPackFile.Wrong(words: words)) { try AvatarPackFile(parsing: text) }
    }

    @Test func aFileOfThePackLiesBesideIt() {
        let folder = URL(filePath: "/tmp/pack")
        #expect(AvatarPackFile.place("cats/one.png", beside: folder)?.lastPathComponent == "one.png")
        #expect(AvatarPackFile.place("\\\\cats\\\\one.png", beside: folder)?.path.hasSuffix("pack/cats/one.png") == true)
        #expect(AvatarPackFile.place("../secret.png", beside: folder) == nil)
        #expect(AvatarPackFile.place("a/../../secret.png", beside: folder) == nil)
        #expect(AvatarPackFile.place("", beside: folder) == nil)
    }

    @Test func whatIsPassedOnReadsBack() throws {
        let text = AvatarPackFile.text("My Cats!", [("Tom", "image/png", Data([9, 8]))])
        let pack = try AvatarPackFile(parsing: text)
        #expect(pack.name == "My Cats!" && pack.groups[0].items[0].name == "Tom" && pack.groups[0].items[0].data.flatMap(AvatarPackFile.inline) == Data([9, 8]))
        #expect(AvatarPackFile.fileName("My Cats!") == "my-cats.harbor-avatars.json" && AvatarPackFile.fileName("猫") == "avatar-pack.harbor-avatars.json")
        #expect(AvatarPackFile.setId("My Cats!") == "set_my-cats" && AvatarPackFile.setId("猫") == "set_set")
        #expect(AvatarPackFile.label("", 2) == "Avatar 3")
    }
}
