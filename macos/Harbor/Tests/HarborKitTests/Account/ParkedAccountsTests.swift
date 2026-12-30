import Foundation
import Testing
@testable import HarborKit

/// Two accounts on one Mac, on folders and stores of the test's own.
final class ParkedAccountsTests {
    let store = MemoryStore(), pictures = MemoryStore(), secrets = MemoryStore()
    let folder = FileManager.default.temporaryDirectory.appending(path: "parked-\(UUID().uuidString)", directoryHint: .isDirectory)
    var owner: DeviceOwner { DeviceOwner(store: store, secrets: secrets) }

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        owner.claim("ann")
        store.set("[dune]", for: "collections.v1")
        store.set("held", for: "vaultHeld.ann")
        store.set("beta", for: UpdateChannel.key)
        store.set("de", for: "uiLanguage")
        pictures.set("boat.gif", for: "launch")
        secrets.set("plex", for: "media-server.token")
        secrets.set("theirs", for: "secrets")
        try put("downloads.json", "ann's downloads")
        try put("LiveTV/playlists", "ann's channels")
        try put("engine/state", "engine")
        try put("usage.json", "this Mac's data")
        store.set("20", for: "usage.mobileLimitGb")
        try put("settings.json", "the app before")
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func put(_ path: String, _ text: String) throws {
        let to = folder.appending(path: path)
        try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: to)
    }

    func text(_ path: String) -> String? { try? String(contentsOf: folder.appending(path: path), encoding: .utf8) }

    func parked(_ flush: @escaping () -> Void = {}) -> ParkedAccounts {
        ParkedAccounts(store: store, others: ["pictures": pictures], secrets: secrets, folder: folder, flush: flush)
    }

    func signIn(_ who: String) { owner.hold(SignedSession(token: "token-\(who)", refresh: "r-\(who)", id: who, username: who, wrapKey: "wrap-\(who)")) }

    func annIsHere() {
        #expect(store.string("collections.v1") == "[dune]")
        #expect(store.string("vaultHeld.ann") == "held", "what was still to be sent as well")
        #expect(store.string("uiLanguage") == "de")
        #expect(pictures.string("launch") == "boat.gif")
        #expect(secrets.string("media-server.token") == "plex")
        #expect(text("downloads.json") == "ann's downloads")
        #expect(text("LiveTV/playlists") == "ann's channels")
    }

    func nothingOfAnns() {
        #expect(store.string("collections.v1") == nil)
        #expect(store.string("vaultHeld.ann") == nil)
        #expect(pictures.keys.isEmpty)
        #expect(secrets.string("media-server.token") == nil)
        #expect(text("downloads.json") == nil)
        #expect(text("LiveTV/playlists") == nil)
    }

    func whatIsTheMacs() {
        #expect(text("usage.json") == "this Mac's data" && store.string("usage.mobileLimitGb") == "20")
        #expect(store.string(UpdateChannel.key) == "beta")
        #expect(text("engine/state") == "engine")
        #expect(text("settings.json") == "the app before")
        #expect(secrets.string("secrets") == "theirs")
    }

    @Test func nothingToDoTouchesNothing() {
        #expect(parked().settle() == .nothing)
        annIsHere()
        #expect(text("Accounts") == nil)
    }

    @Test func theFirstAccountsThingsGoAwayAndComeBack() throws {
        signIn("bob")
        #expect(parked().settle() == .changed(arrived: true))
        nothingOfAnns()
        whatIsTheMacs()
        #expect(store.string("uiLanguage") == "de", "a newcomer starts in the language that was being read")
        #expect(store.string("harborUserId") == "bob")
        #expect(secrets.string("harborToken") == "token-bob")
        #expect(secrets.string("passwordKey.bob") == "wrap-bob")
        #expect(owner.current == "bob")
        #expect(owner.away == ["ann"])
        #expect(owner.pending == nil)
        #expect(owner.held == nil)

        store.set("[heat]", for: "collections.v1")
        store.set("en", for: "uiLanguage")
        try put("downloads.json", "bob's downloads")
        signIn("ann")
        #expect(parked().settle() == .changed(arrived: true))
        annIsHere()
        whatIsTheMacs()
        #expect(store.string("harborUserId") == "ann")
        #expect(owner.away == ["bob"])
        #expect(!FileManager.default.fileExists(atPath: parked().place("ann").path), "nothing left over")
        #expect(secrets.string("parked.ann") == nil)

        signIn("bob")
        _ = parked().settle()
        #expect(store.string("collections.v1") == "[heat]")
        #expect(text("downloads.json") == "bob's downloads")
        #expect(store.string("uiLanguage") == "en")
    }

    /// Killed before any one of the things it writes, going away and coming back: started again, the same end.
    @Test func aMoveCutOffAnywhereIsCarriedOn() throws {
        func settled(_ who: String) throws -> [Moment] {
            signIn(who)
            var seen: [Moment] = []
            let look = { [self] in seen.append(Moment(self)) }
            _ = ParkedAccounts(store: Watched(store, look), others: ["pictures": Watched(pictures, look)], secrets: Watched(secrets, look), folder: folder).settle()
            #expect(seen.count > 15)
            return seen
        }
        for m in try settled("bob") {
            let t = try ParkedAccountsTests()
            try m.restore(t)
            _ = t.parked().settle()
            t.nothingOfAnns()
            t.whatIsTheMacs()
            #expect(t.store.string("harborUserId") == "bob")
            #expect(t.owner.current == "bob" && t.owner.pending == nil)
            t.signIn("ann")
            _ = t.parked().settle()
            t.annIsHere()
        }
        store.set("[heat]", for: "collections.v1")
        try put("downloads.json", "bob's downloads")
        for m in try settled("ann") {
            let t = try ParkedAccountsTests()
            try m.restore(t)
            _ = t.parked().settle()
            t.annIsHere()
            t.whatIsTheMacs()
            #expect(t.owner.current == "ann" && t.owner.pending == nil)
            t.signIn("bob")
            _ = t.parked().settle()
            #expect(t.store.string("collections.v1") == "[heat]")
            #expect(t.text("downloads.json") == "bob's downloads")
        }
    }

    @Test func filesHalfMovedAreCarriedOn() throws {
        signIn("bob")
        // As a crash between two of them leaves it.
        let shelf = parked().place("ann").appending(path: "files")
        try FileManager.default.createDirectory(at: shelf, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: folder.appending(path: "downloads.json"), to: shelf.appending(path: "downloads.json"))
        #expect(parked().settle() == .changed(arrived: true))
        nothingOfAnns()
        signIn("ann")
        _ = parked().settle()
        annIsHere()
    }

    @Test func whenItCannotBePutAwayNobodyIsLetIn() throws {
        signIn("bob")
        // A file where the folder would be.
        try put("Accounts", "in the way")
        #expect(parked().settle() == .failed)
        annIsHere()
        whatIsTheMacs()
        #expect(store.string("harborUserId") == nil)
        #expect(owner.current == "ann")
        #expect(owner.pending == nil)
        #expect(owner.held == nil)
    }

    @Test func secretsThatDoNotStayPutKeepEverythingInPlace() {
        signIn("bob")
        let p = ParkedAccounts(store: store, others: ["pictures": pictures], secrets: Forgetful(secrets), folder: folder)
        #expect(p.settle() == .failed)
        annIsHere()
        #expect(owner.current == "ann")
    }

    @Test func aFileInTheWayIsSetAsideAndNotLost() throws {
        signIn("bob")
        _ = parked().settle()
        try put("Accounts/ann/files/engine", "not one of hers")
        try put("downloads.json", "bob's")
        signIn("ann")
        _ = parked().settle()
        annIsHere()
        signIn("bob")
        _ = parked().settle()
        #expect(text("downloads.json") == "bob's")
    }

    @Test func whatCannotBeReadIsKept() throws {
        signIn("bob")
        _ = parked().settle()
        try put("Accounts/ann/kept.json", "{ torn")
        signIn("ann")
        #expect(parked().settle() == .changed(arrived: true))
        #expect(text("Accounts/ann/kept.json") == "{ torn")
        signIn("bob")
        _ = parked().settle()
        let left = try FileManager.default.contentsOfDirectory(atPath: parked().place("ann").path)
        #expect(left.contains { $0.hasPrefix("kept-") }, "not written over either")
    }

    @Test func aDeletedAccountLeavesNothingAndOthersStay() throws {
        signIn("bob")
        _ = parked().settle()
        store.set("[heat]", for: "collections.v1")
        try put("downloads.json", "bob's")
        owner.erase("bob")
        #expect(parked().settle() == .changed(arrived: false))
        #expect(store.string("collections.v1") == nil)
        #expect(text("downloads.json") == nil)
        whatIsTheMacs()
        #expect(owner.current == nil)
        #expect(store.string("harborUserId") == nil)
        // Ann's are put away here: her sign-in has to bring them out.
        #expect(owner.belongsToAnother("ann"))
        #expect(!owner.belongsToAnother("carl"))
        signIn("ann")
        _ = parked().settle()
        annIsHere()
    }

    @Test func anEndedSignInDoesNotComeBackWithItsAccount() {
        store.set("ann", for: "harborUserId")
        store.set("true", for: "harborEnded")
        secrets.set("old", for: "harborToken")
        signIn("bob")
        _ = parked().settle()
        #expect(store.string("harborEnded") == nil)
        #expect(secrets.string("harborToken") == "token-bob")
        signIn("ann")
        _ = parked().settle()
        #expect(store.string("harborEnded") == nil)
        #expect(secrets.string("harborToken") == "token-ann")
    }

    @Test func anAccountsNameIsNeverAPath() {
        #expect(parked().place("../x").deletingLastPathComponent().lastPathComponent == "Accounts")
        #expect(ParkedAccounts.name("a/b") == "a%2Fb")
        #expect(ParkedAccounts.name("") == "unclaimed")
    }
}

/// Everything as it stood at one moment.
private final class Moment {
    let stores: [[String: String]]
    let files = FileManager.default.temporaryDirectory.appending(path: "moment-\(UUID().uuidString)", directoryHint: .isDirectory)

    init(_ t: ParkedAccountsTests) {
        stores = [t.store, t.pictures, t.secrets].map { s in Dictionary(uniqueKeysWithValues: s.keys.map { ($0, s.string($0)!) }) }
        try? FileManager.default.copyItem(at: t.folder, to: files)
    }

    deinit { try? FileManager.default.removeItem(at: files) }

    func restore(_ t: ParkedAccountsTests) throws {
        for (s, was) in zip([t.store, t.pictures, t.secrets], stores) {
            for k in s.keys { s.remove(k) }
            for (k, v) in was { s.set(v, for: k) }
        }
        try FileManager.default.removeItem(at: t.folder)
        try FileManager.default.copyItem(at: files, to: t.folder)
    }
}

/// Tells before each change to it.
private final class Watched: Store, @unchecked Sendable {
    private let inner: Store, look: () -> Void
    init(_ inner: Store, _ look: @escaping () -> Void) { self.inner = inner; self.look = look }
    func string(_ key: String) -> String? { inner.string(key) }
    func set(_ value: String, for key: String) { look(); inner.set(value, for: key) }
    func remove(_ key: String) { look(); inner.remove(key) }
    var keys: [String] { inner.keys }
}

/// A keychain that takes nothing in.
private final class Forgetful: Store {
    private let inner: Store
    init(_ inner: Store) { self.inner = inner }
    func string(_ key: String) -> String? { inner.string(key) }
    func set(_ value: String, for key: String) {}
    func remove(_ key: String) { inner.remove(key) }
    var keys: [String] { inner.keys }
}
