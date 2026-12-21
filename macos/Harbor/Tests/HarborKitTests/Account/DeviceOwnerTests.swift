import Foundation
import Testing
@testable import HarborKit

// DeviceOwnerTest.kt and ProfileSettingsTest.kt, with the Stremio login kept as a secret.
struct DeviceOwnerTests {
    let store = MemoryStore()
    let secrets = MemoryStore()
    var owner: DeviceOwner { DeviceOwner(store: store, secrets: secrets) }
    var stremio: String? { secrets.string(DeviceOwner.stremio) }

    @Test func signingOutHidesTheStremioLoginUntilTheSameAccountIsBack() {
        owner.arrive("ann")
        secrets.set("ann's", for: DeviceOwner.stremio)
        store.set("what ann watches", for: DeviceOwner.posters)
        owner.leave()
        #expect(stremio == nil)
        #expect(store.string(DeviceOwner.posters) == nil)
        owner.arrive("bob")
        #expect(stremio == nil, "bob doesn't get ann's")
        secrets.set("bob's", for: DeviceOwner.stremio)
        owner.leave()
        owner.arrive("ann")
        #expect(stremio == "ann's")
    }

    @Test func anotherAccountSigningInWithoutASignOutPutsTheFirstAway() {
        owner.arrive("ann")
        secrets.set("ann's", for: DeviceOwner.stremio)
        #expect(!owner.arrive("ann"), "the same one again changes nothing")
        #expect(stremio == "ann's")
        #expect(owner.arrive("bob"))
        #expect(stremio == nil)
        #expect(owner.arrive("ann"))
        #expect(stremio == "ann's")
    }

    @Test func aMacWithStremioAloneBringsItIntoTheFirstAccount() {
        secrets.set("typed", for: DeviceOwner.stremio)
        owner.settle(nil)
        #expect(owner.current == nil)
        #expect(!owner.arrive("ann"), "nobody was put away")
        #expect(stremio == "typed")
        owner.leave()
        owner.arrive("bob")
        #expect(stremio == nil)
    }

    @Test func aMacSignedInBeforeTheUpdateBelongsToThatAccount() {
        secrets.set("ann's", for: DeviceOwner.stremio)
        owner.settle("ann")
        owner.arrive("bob")
        #expect(stremio == nil)
    }

    @Test func aDeletedAccountLeavesNothing() {
        owner.arrive("ann")
        secrets.set("ann's", for: DeviceOwner.stremio)
        store.set("hers", for: DeviceOwner.lastProfile)
        owner.leave(erase: true)
        #expect(store.keys.isEmpty)
        #expect(secrets.keys.isEmpty)
    }

    @Test func choicesMadeWithoutAProfileBecomeTheMainOnes() {
        for (k, v) in [
            "speed.device.tt1.x": "1.5", "autoplay.device": "false", "tracks.device": "theirs", "tracks.main": "its own",
            "recentSearches/-": "dune", "settings.device": "{}", "speed.kid.device": "2",
        ] { store.set(v, for: k) }
        owner.giveChoicesTo("main")
        let now = Dictionary(uniqueKeysWithValues: store.keys.map { ($0, store.string($0)!) })
        #expect(now == [
            "speed.main.tt1.x": "1.5", "autoplay.main": "false", "tracks.main": "its own",
            "recentSearches/main": "dune", "settings.device": "{}", "speed.kid.device": "2",
        ])
    }

    @Test func connectionsMadeWithoutAProfileFillWhatTheMainOneLacks() async {
        secrets.set(
            #"{"device":{"trakt":{"t":900,"v":"tv"},"simkl":{"t":900,"v":"tv"}},"main":{"trakt":{"t":5,"v":"main"}},"kid":{"trakt":{"t":7,"v":"kid"}}}"#,
            for: "signins.v2")
        let trackers = Trackers(store: store, secrets: secrets, version: "0")
        await trackers.giveDeviceSigninsTo("main")
        #expect(await trackers.entries("main")["trakt"]?.v == "main")
        // The oldest possible change: one the account already has wins over it.
        #expect(await trackers.entries("main")["simkl"] == SigninEntry(t: 1, v: "tv"))
        #expect(await trackers.entries(deviceProfile).isEmpty)
        await trackers.forget(["main"])
        #expect(await trackers.entries("main").isEmpty)
        #expect(await trackers.entries("kid")["trakt"]?.v == "kid")
    }

    @Test func settingsMadeWithoutAProfileGoToAnAccountThatHasNone() async throws {
        let (mine, _, service, vault) = unlockedVault(account: "ann")
        let settings = VaultProfileSettings(vault: vault, primary: { "main" }, local: mine)
        let field = try #require(macDefaultSettings.keys.first)
        #expect(await settings.write(deviceProfile, [field: "chosen"]))
        await settings.giveDeviceSettingsTo("main")
        #expect(service.value("main:settings")?[field] == "chosen")
        #expect(mine.string("settings.device") == nil)
        // An account with settings keeps them.
        #expect(await settings.write(deviceProfile, [field: "later"]))
        await settings.giveDeviceSettingsTo("main")
        #expect(service.value("main:settings")?[field] == "chosen")
        #expect(mine.string("settings.device") == nil)
    }
}

struct ProfileSettingsTests {
    let profile = "p1"

    @Test func firstWriteCreatesTheDocument() async throws {
        let (_, _, service, vault) = unlockedVault()
        let settings = VaultProfileSettings(vault: vault)
        #expect(await settings.read(profile) == nil)
        #expect(await settings.write(profile, ["autoSkipIntro": true]))
        let sent = try #require(service.value("\(profile):settings")?.object)
        // The change, on top of the Mac's defaults for everything else.
        #expect(sent["autoSkipIntro"] == true)
        #expect(sent["preferredAudioLangs"] == ["English", "Japanese"])
        #expect(sent["cropMode"] == "fit")
        #expect(sent["autoPlayNextEpisode"] == true)
        #expect(Set(sent.keys) == Set(macDefaultSettings.keys))
        // Never a machine's own setting, a key, or what has its own section.
        for k in ["uiScale", "tmdbKey", "homeRows", "secondaryPrivileges"] { #expect(sent[k] == nil, "\(k)") }
        #expect(await vault.settings(profile) == sent)
        #expect(await settings.read(profile) == sent)
    }

    @Test func aWriteKeepsUnknownFields() async throws {
        let (_, _, service, vault) = unlockedVault()
        service.put("\(profile):settings", rev: 4, ["autoSkipIntro": false, "cropMode": "fill", "aFieldFromANewerMac": "kept"])
        await vault.ingest(try await service.state())
        #expect(await VaultProfileSettings(vault: vault).write(profile, ["autoSkipIntro": true]))
        #expect(service.rev("\(profile):settings") == 5)
        #expect(service.value("\(profile):settings") == ["autoSkipIntro": true, "cropMode": "fill", "aFieldFromANewerMac": "kept"])
        // Written over a copy this Mac hadn't seen: the newer one is the base.
        let (_, _, unseen, stale) = unlockedVault()
        unseen.put("\(profile):settings", rev: 2, ["cropMode": "fill", "aFieldFromANewerMac": "kept"])
        #expect(await VaultProfileSettings(vault: stale).write(profile, ["autoSkipIntro": true]))
        #expect(unseen.value("\(profile):settings") == ["cropMode": "fill", "aFieldFromANewerMac": "kept", "autoSkipIntro": true])
    }

    @Test func nilRemovesAField() async throws {
        let (_, _, service, vault) = unlockedVault()
        service.put("\(profile):settings", rev: 1, ["skipButtonHideSec": 10, "cropMode": "fill"])
        await vault.ingest(try await service.state())
        #expect(await VaultProfileSettings(vault: vault).write(profile, ["skipButtonHideSec": JSON?.none]))
        #expect(service.value("\(profile):settings") == ["cropMode": "fill"])
    }

    @Test func aProfileWithoutSettingsStartsFromThePrimarys() async throws {
        let (_, _, service, vault) = unlockedVault()
        service.put("main:settings", rev: 1, ["cropMode": "fill", "fromTheMain": "yes"])
        await vault.ingest(try await service.state())
        let settings = VaultProfileSettings(vault: vault, primary: { "main" })
        #expect(await settings.write("kid", ["autoSkipIntro": true]))
        #expect(service.value("kid:settings") == ["cropMode": "fill", "fromTheMain": "yes", "autoSkipIntro": true])
    }

    @Test func theDefaultsAreTheMacs() {
        #expect(macDefaultSettings.count > 100)
        #expect(macDefaultSettings["cropMode"] == "fit")
        #expect(macDefaultSettings["cwSources"]?["library"] == true)
    }
}
