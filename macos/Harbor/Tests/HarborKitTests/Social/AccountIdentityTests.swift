import Foundation
import Testing
@testable import HarborKit

@MainActor @Suite struct NameSyncTests {
    private final class Log { var saved: [String] = [], applied: [String] = [], phases: [NameSync.Phase] = [], refuse = false }
    private struct Refused: Error {}

    private func sync(_ name: String, theirs: String?, _ log: Log) -> NameSync {
        NameSync(name: name, load: { theirs }, save: { if log.refuse { throw Refused() }; log.saved.append($0) }, apply: { log.applied.append($0) }, tell: { log.phases.append($0) })
    }

    @Test func theAccountsNameWinsUntilOneIsTypedHere() async {
        let log = Log(), s = sync("Ann", theirs: "Annie", log)
        await s.start()
        #expect(log.applied == ["Annie"] && log.saved.isEmpty && log.phases.last == .idle)
        await s.update("  Anna  ")
        #expect(log.saved == ["Anna"] && log.phases.last == .saved)
    }

    @Test func anAccountWithoutANameTakesThisOneButNeverAGuests() async {
        let log = Log()
        await sync("Ann", theirs: nil, log).start()
        #expect(log.saved == ["Ann"])
        let guest = Log()
        await sync("Guest 4821", theirs: nil, guest).start()
        #expect(guest.saved.isEmpty)
    }

    @Test func aFailedSaveIsTriedAgain() async {
        let log = Log(), s = sync("Ann", theirs: "Ann", log)
        await s.start()
        log.refuse = true
        await s.update("Bea")
        #expect(log.phases.last == .failed)
        log.refuse = false
        await s.retry()
        #expect(log.saved == ["Bea"] && log.phases.last == .saved)
    }

    @Test func theNameIsPatchedAndThePictureSentAsAFile() async throws {
        let http = StubHTTP { _ in HTTPResponse(200, #"{"alias":" Ann "}"#) }
        let a = HarborAccount(store: MemoryStore(["harborUser": "ann"]), secrets: MemoryStore(["harborToken": "t"]), http: http, api: "https://h.test")
        try await a.setAlias("Bea")
        try await a.setPicture(Data([0x89, 1, 2]))
        #expect(http.sent.map(\.method) == ["PATCH", "POST"] && http.sent[0].url == "https://h.test/social/me/profile")
        #expect(http.sent[1].headers["Content-Type"]?.hasPrefix("multipart/form-data; boundary=harbor-") == true && http.sent[1].body?.contains(0x89) == true)
    }
}

@Suite struct WhoPromptTests {
    private let two = [Profile(syncId: "a", name: "A", avatar: nil, color: "#fff", isPrimary: true), Profile(syncId: "b", name: "B", avatar: nil, color: "#fff", isPrimary: false)]

    @Test func everyLaunchAsksUnlessThereIsOnlyOne() {
        let w = WhoPrompt(MemoryStore())
        w.chose("b", now: 1000)
        #expect(w.straightTo(two, locked: { _ in false }, now: 1001) == nil && !w.due(two, now: 9_999_999))
        #expect(w.straightTo([two[0]], locked: { _ in false })?.syncId == "a" && w.straightTo([two[0]], locked: { _ in true }) == nil)
    }

    @Test func aTimedPromptWaitsAndNeverGoesStraightIn() {
        let w = WhoPrompt(MemoryStore())
        w.keep(interval: "15m"); w.chose("b", now: 0)
        #expect(w.straightTo(two, locked: { _ in false }, now: 60_000)?.syncId == "b" && !w.due(two, now: 60_000))
        #expect(w.straightTo(two, locked: { _ in false }, now: 15 * 60_000) == nil && w.due(two, now: 15 * 60_000))
        #expect(w.straightTo(two, locked: { $0.syncId == "b" }, now: 60_000) == nil)
        w.keep(interval: "never")
        #expect(w.straightTo(two, locked: { _ in false }, now: .max / 2)?.syncId == "b" && !w.due(two, now: .max / 2))
    }
}
