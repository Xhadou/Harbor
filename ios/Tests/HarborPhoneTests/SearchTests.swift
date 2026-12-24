import Foundation
import HarborKit
import SwiftUI
import Testing
@testable import HarborPhone

/// A network that answers nothing until it is let go.
actor Held: HTTPClient {
    private(set) var asked: [String] = []
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var open: Bool
    private let answer: @Sendable (String) -> String

    init(open: Bool = false, _ answer: @escaping @Sendable (String) -> String = { _ in "{}" }) { self.open = open; self.answer = answer }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        asked.append(request.url)
        if !open { await withCheckedContinuation { waiting.append($0) } }
        return HTTPResponse(200, answer(request.url))
    }

    func letGo() { open = true; waiting.forEach { $0.resume() }; waiting = [] }
}

@MainActor
func until(_ what: @MainActor () async -> Bool) async throws {
    for _ in 0..<400 { if await what() { return }; try await Task.sleep(for: .milliseconds(10)) }
}

@MainActor
struct ProfileChangeTests {
    private func session(_ app: AppModel, _ id: String, _ http: any HTTPClient) -> BrowseSession {
        BrowseSession(profile: Profile(syncId: id, name: id, color: "#fff", isPrimary: true), profiles: [], settings: nil, descriptors: [], tmdbKey: "key", watched: [], model: app, service: "http://127.0.0.1:1", http: http)
    }

    @Test func aSearchUnderWayOutlivesItsProfile() async throws {
        let app = AppModel(), http = Held(), mark = UUID().uuidString
        var s: BrowseSession? = session(app, "ada-\(mark)", http)
        weak let gone = s
        let search = s!.search
        search.text = "dune"
        search.remember()
        try await until { await !http.asked.isEmpty }
        s = nil
        try await until { gone == nil }
        #expect(gone == nil)
        // The page still stands there while the next one comes in.
        search.text = "dune part"
        search.text = "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567"
        search.links.play()
        search.text = "dune"
        search.retry()
        await http.letGo()
        try await Task.sleep(for: .milliseconds(300))
        let next = session(app, "bea-\(mark)", http)
        #expect(next.search.text.isEmpty && next.search.recent.isEmpty && next.search.groups.isEmpty)
        #expect(session(app, "ada-\(mark)", http).search.recent == ["dune"])
    }

    @Test func aCalendarUnderWayKeepsItsSessionUntilItIsDone() async throws {
        let app = AppModel(), http = Held()
        var s: BrowseSession? = session(app, "ada-\(UUID().uuidString)", http)
        weak let gone = s
        let calendar = s!.calendar
        calendar.source = .all
        let load = Task { await calendar.load() }
        try await until { await !http.asked.isEmpty }
        s = nil
        #expect(gone != nil)
        await http.letGo()
        await load.value
        try await until { gone == nil }
        #expect(gone == nil)
        calendar.onlySaved = true
        calendar.go(1)
        await calendar.load()
        #expect(calendar.shown.isEmpty && !calendar.isNow)
    }
}
