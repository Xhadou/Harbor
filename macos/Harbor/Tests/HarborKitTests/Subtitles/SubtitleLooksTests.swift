import CoreText
import Foundation
import Testing
@testable import HarborKit

struct SubtitleLooksTests {
    @Test func aLookIsKeptUsedAndRemoved() throws {
        let store = MemoryStore(), looks = SavedLooks(store)
        #expect(looks.all.map(\.id) == ["english", "foreign", "arabic"] && store.string(SavedLooks.key) == nil)
        let mine: JSON.Object = ["subFontSize": 55, "subFontColor": "#FFE45E", "theme": "x"]
        #expect(looks.add("  ", mine) == nil)
        let made = try #require(looks.add(" My  Look ", mine))
        #expect(made.id == "my-look-3" && made.name == "My  Look" && made.values["subFontSize"] == 55 && made.values["theme"] == nil)
        #expect(made.values.count == SavedLooks.fields.count && made.matches(mine) && !made.matches(["subFontSize": 54]))
        looks.replace(made.id, ["subFontSize": 20])
        #expect(looks.all.last?.values["subFontSize"] == 20)
        looks.remove("english")
        #expect(looks.all.map(\.id) == ["foreign", "arabic", "my-look-3"])
        for n in 0..<20 { _ = looks.add("n\(n)", nil) }
        #expect(looks.all.count == SavedLooks.most && Set(looks.all.map(\.id)).count == SavedLooks.most)
    }

    @Test func whatAnotherVersionWroteStays() throws {
        let store = MemoryStore(), looks = SavedLooks(store)
        store.set(#"[{"id":"a","name":"A","icon":"x","values":{"subFontSize":30,"subShadow":3}},{"id":"","name":"no"},7]"#, for: SavedLooks.key)
        #expect(looks.all.map(\.id) == ["a"])
        looks.replace("a", ["subFontSize": 31])
        let kept = try #require(try JSON(parsing: store.string(SavedLooks.key)!).array?.first?.object)
        #expect(kept.string("icon") == "x" && kept.object("values")?.double("subShadow") == 3 && kept.object("values")?.double("subFontSize") == 31)
        store.set("[]", for: SavedLooks.key)
        #expect(looks.all.isEmpty)
    }

    @Test func theFilesOwnLookAtOnesOwnSize() {
        #expect(SubtitleLook(settings: ["subAssOverride": "no", "subAssNormalizeSize": true]).own == "scale")
        #expect(SubtitleLook(settings: ["subAssOverride": "no"]).own == "no")
        #expect(SubtitleLook(settings: ["subAssOverride": "force", "subAssNormalizeSize": true]).own == "force")
    }

    @Test func aFontOfOnesOwn() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "fonts-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let system = try #require(["/System/Library/Fonts/Supplemental/Impact.ttf", "/System/Library/Fonts/Supplemental/Courier New.ttf"].first { FileManager.default.fileExists(atPath: $0) })
        let fonts = SubtitleFonts(folder: dir.appending(path: "kept"))
        let entry = try fonts.add(URL(filePath: system), now: 1_700_000_000_000)
        let id = try #require(entry.string("id"))
        #expect(entry.string("format") == "truetype" && entry.string("name") == URL(filePath: system).deletingPathExtension().lastPathComponent)
        #expect(fonts.usable == [id])
        let settings: JSON.Object = ["customFonts": [.object(entry)], "subFontFamily": .string("custom:\(id)")]
        #expect(SubtitleFonts.listed(settings).map(\.value) == ["custom:\(id)"])
        #expect(SubtitleLook(settings: settings).family == entry.string("family") && SubtitleLook.family(of: "custom:gone", settings) == "Inter")
        fonts.remove(id)
        #expect(fonts.usable.isEmpty && FileManager.default.fileExists(atPath: system))

        func refused(_ name: String, _ data: Data) -> SubtitleFonts.Refused? {
            let f = dir.appending(path: name)
            try? data.write(to: f)
            do throws(SubtitleFonts.Refused) { _ = try fonts.add(f); return nil } catch { return error }
        }
        #expect(refused("a.ttf", Data("not a font".utf8)) == .unreadable)
        #expect(refused("a.zip", Data([1])) == .unsupported("zip"))
        #expect(refused("b.ttf", Data(count: 5 * 1_048_576)) == .tooLarge(mb: "5.0"))
        #expect(SubtitleFonts.id(ofFile: "harbor-custom-../x.ttf") == nil && SubtitleFonts.id(ofFile: "harbor-custom-ab-1.woff2") == "ab-1")
    }
}
