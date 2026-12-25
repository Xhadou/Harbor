import Foundation
@testable import HarborKit
@testable import HarborPhone
import Testing
import UIKit

/// A keychain as a phone has it: while that is locked it gives nothing and takes nothing.
private final class LockedItems: KeychainItems {
    private let state: Locked<(locked: Bool, items: [String: Data])>
    init(_ items: [String: String] = [:], locked: Bool = false) { state = Locked((locked, items.mapValues { Data($0.utf8) })) }
    var locked: Bool { get { state.withLock { $0.locked } } set { state.withLock { $0.locked = newValue } } }
    var there: [String: String] { state.withLock { $0.items.mapValues { String(decoding: $0, as: UTF8.self) } } }

    func read(_ service: String, _ key: String) -> (status: OSStatus, data: Data?) {
        state.withLock { s in s.items[key].map { s.locked ? (errSecInteractionNotAllowed, nil) : (errSecSuccess, $0) } ?? (s.locked ? errSecInteractionNotAllowed : errSecItemNotFound, nil) }
    }
    func all(_ service: String) -> (status: OSStatus, items: [String: Data]) {
        state.withLock { $0.locked ? (errSecInteractionNotAllowed, [:]) : $0.items.isEmpty ? (errSecItemNotFound, [:]) : (errSecSuccess, $0.items) }
    }
    func write(_ service: String, _ key: String, _ data: Data) -> OSStatus {
        state.withLock { s in if s.locked { return errSecInteractionNotAllowed }; s.items[key] = data; return errSecSuccess }
    }
    func delete(_ service: String, _ key: String) -> OSStatus {
        state.withLock { s in if s.locked { return errSecInteractionNotAllowed }; return s.items.removeValue(forKey: key) == nil ? errSecItemNotFound : errSecSuccess }
    }
    func keys(_ service: String) -> (status: OSStatus, keys: [String]) {
        state.withLock { $0.locked ? (errSecInteractionNotAllowed, []) : (errSecSuccess, Array($0.items.keys)) }
    }
}

/// What can't be read is never taken for missing.
struct LockedKeychainTests {
    private func store(_ items: LockedItems, locks: Bool = true) -> KeychainStore { KeychainStore(service: "test.\(UUID().uuidString)", items: items, locks: locks) }

    @Test func nothingThereAndNotReadableAreTwoAnswers() {
        let items = LockedItems(["harborToken": "t"], locked: true), s = store(items)
        #expect(s.answer("harborToken") == .shut && s.answer("other") == .shut && !s.learn())
        items.locked = false
        #expect(s.learn() && s.answer("harborToken") == .found("t") && s.answer("other") == .none)
    }

    @Test func whatWasReadIsKnownWhileThePhoneIsLocked() {
        let items = LockedItems(["a": "1", "b": "2"]), s = store(items)
        #expect(s.learn())
        items.locked = true
        #expect(s.string("a") == "1" && s.answer("c") == .none && Set(s.keys) == ["a", "b"])
        // Locked again meanwhile, and asked again.
        #expect(!s.learn() && s.string("b") == "2")
    }

    /// A session renewed while a film is heard on a locked phone.
    @Test func whatChangesWhileItIsLockedIsWrittenAfterwards() {
        let items = LockedItems(["token": "old", "gone": "1"]), s = store(items)
        #expect(s.learn())
        items.locked = true
        s.set("new", for: "token"); s.remove("gone"); s.set("x", for: "more")
        #expect(s.string("token") == "new" && s.string("gone") == nil && Set(s.keys) == ["token", "more"])
        s.save()
        #expect(items.there == ["token": "old", "gone": "1"])
        items.locked = false
        // Not the old one, before it is written either.
        #expect(s.string("token") == "new" && s.string("gone") == nil)
        s.save()
        #expect(items.there == ["token": "new", "more": "x"])
        items.locked = true
        s.set("newer", for: "token")
        items.locked = false
        #expect(s.learn() && s.string("token") == "newer" && items.there["token"] == "newer")
    }

    @Test func theMacsRemembersNothing() {
        let items = LockedItems(["a": "1"]), s = store(items, locks: false)
        #expect(s.string("a") == "1")
        items.locked = true
        #expect(s.string("a") == nil && s.keys.isEmpty)
        s.set("2", for: "a")
        items.locked = false
        #expect(s.string("a") == "1")
    }
}

/// The app started by iOS with the phone locked, and opened later in that same process.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct LockedStartTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "locked-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let notices = NotificationCenter()
    private let store: DefaultsStore

    init() throws { store = DefaultsStore(try #require(UserDefaults(suiteName: "locked-\(UUID().uuidString)"))) }

    private final class Made { var count = 0, center: DownloadCenter? }

    private func signIn() {
        store.set("sam", for: "harborUser"); store.set("acct-1", for: "harborUserId")
        store.set(encodeRoster([Profile(syncId: "p1", name: "Sam", color: "#888888", isPrimary: true, kid: false), Profile(syncId: "p2", name: "Lea", color: "#888888", isPrimary: false, kid: false)]), for: "roster")
    }

    private func running(_ items: LockedItems, _ made: Made, _ phone: PhoneFetcher, service: String = "http://127.0.0.1:1", settings: @escaping () -> Set<String>? = { [] }) -> Running {
        let secrets = KeychainStore(service: "test.\(UUID().uuidString)", items: items, locks: true), store = store, folder = folder
        return Running(reads: { secrets.learn() && NewInstall(store: store, secrets: secrets, onDisk: settings).settle() }, save: { secrets.save() }, inFront: { false }, notices: notices) {
            made.count += 1
            // Nobody answers there, unless a test does.
            let app = AppModel(environment: ["HARBOR_SERVICE_URL": service, "HARBOR_DEV_OUTSIDE": "http://127.0.0.1:1"], store: store, secrets: secrets)
            let c = DownloadCenter(extras: app.extras, host: DownloadHost(extras: app.extras, place: DownloadPlace(folder: folder), fetcher: phone, net: DownloadNet(.wifi)))
            app.extras.downloads = c
            made.center = c
            c.follow(app)
            return app
        }
    }

    /// As long as it takes: only the suite's own limit ends it.
    private func until(_ done: () -> Bool) async throws { while !done() { try await Task.sleep(for: .milliseconds(5)) } }

    /// A download the system goes on with, and its place in the list.
    private func going(_ film: SlowFilm, _ phone: PhoneFetcher) throws -> Task<Void, any Error> {
        var s = AddonStream(addonId: "a", addonName: "Ember")
        s.url = film.address
        var d = DownloadItem(id: "1", titleId: "tt1", type: "movie", name: "Film", videoId: "tt1", source: DownloadSource(s), path: folder.appending(path: "film.mkv").path, startedAt: 1)
        d.owner = "p1"; d.status = .downloading
        DownloadPlace(folder: folder).keep([d])
        let steps = phone.start(.init(id: d.id, url: film.address, destination: d.file))
        return Task { for try await _ in steps {} }
    }

    @Test(arguments: [UIApplication.protectedDataDidBecomeAvailableNotification, UIApplication.didBecomeActiveNotification]) func unlockedAndOpenedItIsWhereASignedInOwnerBelongs(_ notice: Notification.Name) async throws {
        signIn()
        let items = LockedItems(["harborToken": "t", "harborRefresh": "r", "vaultKey.acct-1": "k"], locked: true), film = try await SlowFilm(.init(size: 1 << 20, pause: .zero, holds: 1 << 18)), made = Made()
        let phone = PhoneFetcher(folder, way: { .wifi }) { _ in .ephemeral }, down = try going(film, phone), kept = store.keys.count
        let r = running(items, made, phone)
        try await until { film.requests.count == 1 }
        notices.post(name: notice, object: nil)
        // Nothing is made of what can't be read, and nothing is touched.
        #expect(r.app == nil && r.curfew == nil && made.count == 0 && !r.refused && store.keys.count == kept && items.there.count == 3)
        items.locked = false
        notices.post(name: notice, object: nil)
        let app = try #require(r.app)
        #expect(app.phase == .who && app.harbor.signedIn && app.profiles.map(\.syncId) == ["p1", "p2"] && app.gate == nil && r.curfew != nil)
        let c = try #require(made.center)
        try await until { c.isRunning("1") }
        #expect(!c.resting)
        // Locked while it stands there, and opened again: the same app.
        items.locked = true
        #expect(app.secrets.string("harborToken") == "t")
        items.locked = false
        notices.post(name: notice, object: nil)
        #expect(made.count == 1 && r.app === app)
        film.change { $0.holds = nil }
        try await until { c["1"]?.status == .done }
        // Never stopped nor begun again.
        #expect(film.requests == [0] && app.phase == .who && items.there["harborToken"] == "t")
        down.cancel()
    }

    /// The hour the session lasts ends while something plays on a locked phone.
    @Test func whatWasWatchedOnALockedPhoneIsSentOnceItIsOpened() async throws {
        signIn()
        let state = Locked((good: "t", renewals: 0, pushed: [String](), refused: 0)), roster = try #require(store.string("roster"))
        let service = try await Loopback { r in
            if r.path.hasSuffix("/token/refresh") {
                return state.withLock { s in s.renewals += 1; s.good = "t\(s.renewals)"; return .text(#"{"token":"\#(s.good)","refresh":"r\#(s.renewals)"}"#) }
            }
            guard state.withLock({ s in let ok = r.headers["authorization"] == "Bearer \(s.good)"; if !ok { s.refused += 1 }; return ok }) else { return .text(#"{"error":"auth_required"}"#, status: 401) }
            if r.path.hasSuffix("/sync/v1/state") { return .text(#"{"rev":1,"docs":[{"key":"account:profiles","rev":1,"value":\#(roster)}]}"#) }
            if r.path.hasSuffix("/sync/v1/push") { state.withLock { $0.pushed.append(r.body) }; return .text(#"{"results":[{"ok":true,"rev":1}]}"#) }
            return .text("{}", status: 404)
        }
        let items = LockedItems(["harborToken": "t", "harborRefresh": "r", "vaultKey.acct-1": Data(repeating: 7, count: 32).base64EncodedString()]), made = Made()
        let r = running(items, made, PhoneFetcher(folder, way: { .wifi }) { _ in .ephemeral }, service: service.origin), app = try #require(r.app)
        // The short waits are over at once; the half minute ends only by being ended.
        let rests = Locked(false)
        app.watching.rest = { if $0 >= 30 { rests.withLock { $0 = true }; _ = try? await Task.sleep(for: .seconds(3600)) } }
        try await until { app.accountRead > 0 }
        items.locked = true
        state.withLock { $0.good = "none"; $0.pushed = []; $0.refused = 0 }
        #expect(await app.vault.keep("p1", [.marks(id: "tt9", episodes: [], on: true, t: 1)]))
        await app.watching.settled()
        try await until { rests.withLock { $0 } }
        #expect(state.withLock { $0.refused > 0 && $0.renewals == 0 && $0.pushed.isEmpty } && app.harbor.signedIn && !app.harbor.ended && app.phase == .who)
        items.locked = false
        notices.post(name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
        try await until { state.withLock { $0.pushed.contains { $0.contains("p1:sealed.watched") } } }
        #expect(state.withLock { $0.renewals } == 1)
        #expect(items.there["harborToken"] == "t1" && items.there["harborRefresh"] == "r1" && !app.harbor.ended)
        try await until { app.watching.unsent == 0 }
    }

    private var idle: PhoneFetcher { PhoneFetcher(folder, way: { .wifi }) { _ in .ephemeral } }

    /// Deleted and installed again: the keychain is all there is of the last one.
    @Test func aNewInstallBeginsAtTheSignIn() {
        let items = LockedItems(["harborToken": "t", "harborRefresh": "r", "vaultKey.acct-1": "k"], locked: true), r = running(items, Made(), idle)
        #expect(r.app == nil && items.there.count == 3)
        items.locked = false
        r.look()
        #expect(r.app?.phase == .signIn && r.app?.harbor.signedIn == false && items.there.isEmpty)
    }

    /// Restarted and not unlocked yet: neither can be read, then the keychain before the settings.
    @Test func settingsThatComeLaterAreWaitedFor() {
        let items = LockedItems(["harborToken": "t", "harborRefresh": "r", "vaultKey.acct-1": "k"], locked: true), made = Made()
        let r = running(items, made, idle) { ["harborUserId", "harborUser"] }
        items.locked = false
        r.look()
        #expect(r.app == nil && made.count == 0 && items.there.count == 3)
        signIn()
        r.look()
        #expect(r.app?.phase == .who && r.app?.harbor.signedIn == true && items.there.count == 3)
    }

    /// A notice pressed with Harbor closed is told before there is an app, on a locked phone long before.
    @Test func aPressedNoticeWaitsForItsProfile() async throws {
        signIn()
        let secrets = ["harborToken": "t", "harborRefresh": "r", "vaultKey.acct-1": Data(repeating: 7, count: 32).base64EncodedString()]
        let p = try #require(NoticeDoor.pressed(["link": SharedTitle(type: "series", id: "tt5").address, "profile": "p2"]))
        #expect(p.of == "p2" && NoticeDoor.pressed(["profile": "p2"]) == nil)
        for who in ["p2", "p1"] {
            let items = LockedItems(secrets, locked: true), r = running(items, Made(), idle)
            r.open(p.link, of: p.of)
            #expect(r.app == nil)
            items.locked = false
            r.look()
            let app = try #require(r.app)
            #expect(app.phase == .who && app.linked != nil && app.pages.isEmpty)
            app.enter(try #require(app.profiles.first { $0.syncId == who }))
            try await until { app.linked == nil }
            try await Task.sleep(for: .milliseconds(60))
            // Whoever else comes in finds only Harbor open.
            #expect(app.pages.map { if case .title(let t) = $0.page { t.id } else { "" } } == (who == "p2" ? ["tt5"] : []))
        }
    }

    @Test func whoeverIsTrulySignedOutSignsIn() async throws {
        let items = LockedItems(locked: true), film = try await SlowFilm(.init(size: 1 << 20, holds: 1 << 18)), made = Made()
        let phone = PhoneFetcher(folder, way: { .wifi }) { _ in .ephemeral }, down = try going(film, phone)
        let r = running(items, made, phone)
        try await until { film.requests.count == 1 }
        #expect(r.app == nil)
        items.locked = false
        r.look()
        #expect(r.app?.phase == .signIn && r.app?.gate != nil)
        let c = try #require(made.center)
        try await until { c.resting }
        // The system's download ends with it.
        _ = await down.result
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "film.mkv").path) == false && !c.isRunning("1"))
        await c.leave()
    }
}
