import Foundation
import Testing
@testable import HarborUI

struct OldAnswersTests {
    @Test func whatTheSystemWroteGoesOnceAndTheRestStays() throws {
        let name = "old-answers-\(UUID().uuidString)", files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: name), noted = try #require(UserDefaults(suiteName: name))
        defer { try? files.removeItem(at: folder); noted.removePersistentDomain(forName: name) }
        try files.createDirectory(at: folder.appending(path: "fsCachedData"), withIntermediateDirectories: true)
        func put(_ file: String) throws { try Data("key".utf8).write(to: folder.appending(path: file)) }
        func isThere(_ file: String) -> Bool { files.fileExists(atPath: folder.appending(path: file).path) }
        for f in ["Cache.db", "Cache.db-wal", "fsCachedData/A", "home-me.json"] { try put(f) }
        AppPaths.dropOldAnswers(in: folder, noted: noted)
        #expect(!isThere("Cache.db") && !isThere("Cache.db-wal") && !isThere("fsCachedData") && isThere("home-me.json"))
        try put("Cache.db")
        AppPaths.dropOldAnswers(in: folder, noted: noted)
        #expect(isThere("Cache.db"))
    }
}
