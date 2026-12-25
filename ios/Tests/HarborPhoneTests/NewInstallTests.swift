import Foundation
@testable import HarborKit
@testable import HarborPhone
import Testing

/// Every way a start can find the keychain and the settings.
@MainActor
struct NewInstallTests {
    private let left = ["harborToken": "t", "harborRefresh": "r", "vaultKey.acct-1": "k", "passwordKey.acct-1": "w", "parked.acct-2": "{}", "stremio.p1": "s"]
    private let signedIn = ["harborUser": "sam", "harborUserId": "acct-1", "harborKnown": "true", "roster": "{}", "uiLanguage": "de"]

    private final class Asked { var disk = 0, clears = 0 }
    private func install(_ store: MemoryStore, _ secrets: any Store, _ asked: Asked = Asked(), disk: Set<String>?) -> NewInstall {
        NewInstall(store: store, secrets: secrets, onDisk: { asked.disk += 1; return disk }) { asked.clears += 1 }
    }

    @Test func theFirstEver() {
        let store = MemoryStore(), secrets = MemoryStore()
        #expect(install(store, secrets, disk: []).settle())
        #expect(store.keys == [NewInstall.key] && secrets.keys.isEmpty)
    }

    /// Something else may have written a setting before anybody asked.
    @Test func installedAgainEverythingTheLastOneLeftGoesOnce() {
        let store = MemoryStore(["uiLanguage": "de"]), secrets = MemoryStore(left), asked = Asked()
        #expect(install(store, secrets, asked, disk: ["uiLanguage"]).settle())
        #expect(secrets.keys.isEmpty && asked.clears == 1 && store.string("uiLanguage") == "de")
        #expect(!HarborAccount(store: store, secrets: secrets).signedIn)
        // Signed in since: the next starts leave it alone.
        for (k, v) in signedIn { store.set(v, for: k) }
        for (k, v) in left { secrets.set(v, for: k) }
        for _ in 0..<2 { #expect(install(store, secrets, asked, disk: []).settle()) }
        #expect(Set(secrets.keys) == Set(left.keys) && asked.clears == 1 && HarborAccount(store: store, secrets: secrets).signedIn)
    }

    /// Over an app that never wrote down that it was here.
    @Test(arguments: [["harborUserId": "acct-1", "harborUser": "sam"], ["harborUser": "sam", "harborUserId": "acct-1", "harborKnown": "true", "roster": "{}"]])
    func anUpdateLeavesWhoeverIsSignedIn(_ had: [String: String]) {
        let store = MemoryStore(had), secrets = MemoryStore(left), asked = Asked()
        #expect(install(store, secrets, asked, disk: nil).settle())
        #expect(Set(secrets.keys) == Set(left.keys) && asked.clears == 0 && asked.disk == 0 && store.string(NewInstall.key) == "true")
        #expect(had.allSatisfy { store.string($0.key) == $0.value })
    }

    /// Signed out here, with another account's things put away: its keys stay.
    @Test(arguments: [["harborKnown": "true"], ["accountsAway": #"["acct-2"]"#], ["accountOwner": "acct-1"]]) func anUpdateOverASignedOutAppKeepsWhatIsPutAway(_ had: [String: String]) {
        let store = MemoryStore(had), secrets = MemoryStore(["parked.acct-2": "{}", "vaultKey.acct-1": "k"])
        #expect(install(store, secrets, disk: []).settle() && secrets.keys.count == 2)
    }

    /// The file is there and can't be read, or says what the settings don't give.
    @Test(arguments: [nil, ["harborUserId", "uiLanguage"], [NewInstall.key]] as [Set<String>?]) func settingsThatCantBeReadAreNotNone(_ disk: Set<String>?) {
        let store = MemoryStore(), secrets = MemoryStore(left), asked = Asked()
        #expect(!install(store, secrets, asked, disk: disk).settle())
        #expect(Set(secrets.keys) == Set(left.keys) && asked.clears == 0 && store.keys.isEmpty)
    }

    /// The keychain didn't take the end of a sign-out.
    @Test func aSessionWithoutAnAccountIsNone() {
        let store = MemoryStore([NewInstall.key: "true", "harborKnown": "true"]), secrets = MemoryStore(left)
        #expect(install(store, secrets, disk: nil).settle())
        #expect(!HarborAccount(store: store, secrets: secrets).signedIn && secrets.string("vaultKey.acct-1") == "k" && secrets.string("harborRefresh") == nil)
    }

    /// In the middle of a change of hands the id is away for a moment, and the change sees to the session itself.
    @Test func aChangeOfHandsIsLeftToItself() {
        let store = MemoryStore([NewInstall.key: "true"]), secrets = MemoryStore(left)
        DeviceOwner(store: store, secrets: secrets).write(.init(from: "acct-1", to: "acct-2", stage: .cleared))
        #expect(install(store, secrets, disk: nil).settle() && secrets.string("harborToken") == "t")
    }

    /// Another account's coming in puts the settings away, but not that Harbor is here.
    @Test func whatSaysItStaysWithThePhone() { #expect(ParkedAccounts.deviceKeys.contains(NewInstall.key)) }

    @Test func theSettingsFile() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).plist")
        #expect(NewInstall.names(in: file) == [])
        try PropertyListSerialization.data(fromPropertyList: ["harbor.roster": "{}", "AppleLanguages": ["de"]] as [String: Any], format: .binary, options: 0).write(to: file)
        #expect(NewInstall.names(in: file) == ["roster"])
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        #expect(NewInstall.names(in: file) == nil)
        try FileManager.default.removeItem(at: file)
    }
}
