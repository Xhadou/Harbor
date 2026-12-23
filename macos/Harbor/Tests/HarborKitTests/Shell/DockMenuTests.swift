import Foundation
import Testing
@testable import HarborKit

struct DockMenuTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("dock-\(UUID().uuidString)")
    private func titles(_ n: Int) -> [DockTitle] { (0..<n).map { DockTitle(id: "tt\($0)", title: "Film \($0)") } }
    private func menu(pin: Bool = false, kid: Bool = false, _ n: Int = 7) -> QuitMenu {
        QuitMenu(profileId: "a", hasPin: pin, kid: kid, recent: titles(n), recentTitle: "Continue Watching", search: "Search", settings: "Settings")
    }
    private func profile(_ id: String, kid: Bool = false) -> Profile { Profile(syncId: id, name: id, color: "#fff", isPrimary: id == "a", kid: kid) }

    @Test func aProfileWithAPinAndAChildsLeaveNoTitlesOnDisk() {
        #expect(menu().recent.map(\.id) == ["tt0", "tt1", "tt2", "tt3", "tt4"])
        #expect(menu(pin: true).recent.isEmpty)
        #expect(menu(kid: true).recent.isEmpty)
    }

    @Test func theFileHasTheShapeTheDocksPlugInReads() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var m = menu(pin: false, 1)
        m.recent[0].subtitle = "S1 E2"
        try m.save(in: folder)
        let o = try JSON(parsing: String(contentsOf: folder.appendingPathComponent("dock-menu.json"), encoding: .utf8)).object
        #expect(o?["profileId"]?.string == "a" && o?["recentTitle"]?.string == "Continue Watching" && o?["search"]?.string == "Search")
        #expect(o?["recent"]?.array?.first?["subtitle"]?.string == "S1 E2")
        #expect(m.recent[0].label == "Film 0 · S1 E2")
    }

    @Test func aChoiceIsTakenOnceAndNotLate() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("dock-choice.json")
        try #"{"action":"resume","id":"tt1","profileId":"a","at":1000}"#.write(to: file, atomically: true, encoding: .utf8)
        #expect(DockChoice.take(in: folder, now: 2000) == DockChoice(.resume, id: "tt1", profileId: "a", at: 1000))
        #expect(DockChoice.take(in: folder, now: 2000) == nil)
        try #"{"action":"search","at":1000}"#.write(to: file, atomically: true, encoding: .utf8)
        #expect(DockChoice.take(in: folder, now: 62_000) == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func aTitleOpensItsOwnProfileOnlyWithoutAPin() {
        let all = [profile("a"), profile("b"), profile("k", kid: true)]
        let pinned: (Profile) -> Bool = { $0.syncId == "b" }
        let mine = DockChoice(.resume, id: "tt1", profileId: "a").plan(profiles: all, hasPin: pinned)
        #expect(mine.acts && mine.profile?.syncId == "a")
        for id in ["b", "k", "gone"] { #expect(!DockChoice(.resume, id: "tt1", profileId: id).plan(profiles: all, hasPin: pinned).acts) }
        let search = DockChoice(.search).plan(profiles: all, hasPin: pinned)
        #expect(search.acts && search.profile == nil)
    }
}
