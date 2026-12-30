import Foundation
import Testing
@testable import HarborKit

/// Settings › where each field goes, and that a write keeps what this build doesn't know.
struct SettingsStorageTests {
    private func profile(_ id: String, primary: Bool = false, linked: Bool = true) -> Profile {
        var p = parseRoster(["profiles": [["syncId": .string(id), "name": .string(id), "isPrimary": .bool(primary)]]])[0]
        p.settingsLinked = linked
        return p
    }

    private func writer(_ store: MemoryStore, _ vault: Vault, primary: String? = nil) -> SettingsWriter {
        SettingsWriter(vault: vault, profiles: VaultProfileSettings(vault: vault, primary: { primary }, local: store), device: DeviceSettings(store: store))
    }

    @Test func scopes() {
        #expect(SettingScope.of("mpvQuality") == .device)
        #expect(SettingScope.of("tmdbKey") == .sealed)
        #expect(SettingScope.of("homeRows") == .section)
        #expect(SettingScope.of("traktAccessToken") == .leftAlone)
        #expect(SettingScope.of("subFontSize") == .synced)
        for field in keyFields { #expect(SettingScope.of(field) == .sealed) }
        // A field the shared document's defaults carry is never this Mac's alone.
        for field in macDefaultSettings.keys { #expect(SettingScope.of(field) == .synced, "\(field)") }
    }

    @Test func aChangeReachesTheProfilesSharingSettingsOnly() async throws {
        let (store, _, service, vault) = unlockedVault()
        let list = [profile("main", primary: true), profile("shared"), profile("alone", linked: false)]
        for id in ["main", "shared", "alone"] {
            service.put("\(id):settings", rev: 1, ["subFontSize": 32, "aFieldFromANewerMac": ["kept": true]])
        }
        await vault.ingest(try await service.state())
        #expect(await writer(store, vault, primary: "main").write(["subFontSize": 40], for: "shared", among: list))
        #expect(service.value("shared:settings")?["subFontSize"] == 40)
        #expect(service.value("main:settings")?["subFontSize"] == 40)
        #expect(service.value("alone:settings")?["subFontSize"] == 32)
        #expect(await writer(store, vault, primary: "main").write(["subFontSize": 50, "autoSkipIntro": true], for: "alone", among: list))
        #expect(service.value("alone:settings") == ["subFontSize": 50, "aFieldFromANewerMac": ["kept": true], "autoSkipIntro": true])
        #expect(service.value("main:settings") == ["subFontSize": 40, "aFieldFromANewerMac": ["kept": true]])
    }

    @Test func eachPartGoesToItsPlace() async throws {
        let (store, _, service, vault) = unlockedVault()
        let list = [profile("main", primary: true), profile("other")]
        store.set(#"{"aFieldFromANewerMac":1}"#, for: "settings.thisMac")
        let w = writer(store, vault, primary: "main")
        #expect(await w.write(["mpvQuality": "quality", "rdKey": "own", "homeRows": [], "traktAccessToken": "x", "autoSkipIntro": true], for: "other", among: list))
        #expect(DeviceSettings(store: store).document() == ["aFieldFromANewerMac": 1, "mpvQuality": "quality"])
        #expect(await vault.sealedSetting("other", "rdKey") == "own")
        #expect(await vault.sealedSetting("main", "rdKey") == nil)
        for id in ["main", "other"] {
            let doc = try #require(service.value("\(id):settings")?.object)
            #expect(doc["autoSkipIntro"] == true)
            for k in ["mpvQuality", "rdKey", "homeRows", "traktAccessToken"] { #expect(doc[k] == nil) }
        }
        #expect(await w.write(["mpvQuality": nil, "rdKey": nil], for: "other", among: list))
        #expect(DeviceSettings(store: store).document() == ["aFieldFromANewerMac": 1])
        #expect(await vault.sealedSetting("other", "rdKey") == nil)
    }

    @Test func theStreamingServicesGoToTheirOwnSection() async throws {
        let (store, secrets, service, _) = unlockedVault()
        let list = [profile("main", primary: true), profile("other"), profile("alone", linked: false)]
        for p in list { service.put("\(p.syncId):settings", rev: 1, ["theme": "sea"]) }
        service.put("main:services", rev: 1, ["netflix": true, "later": ["x": [1]]])
        // The first write doesn't come through.
        let harbor = HarborAccount(store: store, secrets: secrets, http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test")
        let vault = Vault(store: store, secrets: secrets, harbor: harbor, sync: LosesTheAnswer(service, lands: false))
        await vault.ingest(try await service.state())
        #expect(await writer(store, vault, primary: "main").write(["streaming": ["netflix": false, "tubi": true]], for: "other", among: list))
        #expect(service.value("other:services") == ["netflix": false, "tubi": true])
        #expect(service.value("main:services") == ["netflix": false, "later": ["x": [1]], "tubi": true], "the others on the shared settings too")
        #expect(service.value("alone:services") == nil)
        for p in list { #expect(service.value("\(p.syncId):settings") == ["theme": "sea"]) }
        // Read as the settings' own field, from the account too: the primary's until the profile has its own.
        await vault.ingest(try await service.state())
        #expect(await vault.withServices("other", primary: "main", ["theme": "sea"]) == ["theme": "sea", "streaming": ["netflix": false, "tubi": true]])
        #expect(await vault.withServices("alone", primary: "main", [:])["streaming"] == service.value("main:services"))
    }

    @Test func theSettingsFromBeforeAProfileHadItsOwnComeBack() async throws {
        let (store, _, service, vault) = unlockedVault()
        let list = [profile("main", primary: true), profile("other"), profile("alone", linked: false)]
        service.put("main:settings", rev: 1, ["subFontSize": 32, "theme": "sea", "aFieldFromANewerMac": 1])
        service.put("alone:settings", rev: 1, ["subFontSize": 60, "autoSkipIntro": true, "anotherNewField": 2])
        await vault.ingest(try await service.state())
        let w = writer(store, vault, primary: "main"), back = SettingsRecovery(w), device = DeviceSettings(store: store)
        #expect(await w.write(["mpvQuality": "quality", "tmdbKey": "shared"], for: "main", among: list))
        device.write(["mpvQuality": "fast"], "alone")
        let mine: @Sendable (String) async -> String? = { await vault.sealedSetting("alone", $0) }
        // Only a profile on its own has anything to bring back, and only while a key says something is gone.
        #expect(await !back.isOffered(to: "other", among: list) { _ in nil })
        #expect(await back.isOffered(to: "alone", among: list, using: mine))
        #expect(await !back.isOffered(to: "alone", among: list) { await vault.sealedSetting("main", $0) })
        #expect(await back.recover("alone", among: list))
        #expect(await !back.isOffered(to: "alone", among: list, using: mine))
        let doc = try #require(service.value("alone:settings")?.object)
        #expect(doc["subFontSize"] == 32 && doc["theme"] == "sea" && doc["autoSkipIntro"] == nil)
        #expect(device.document("alone")["mpvQuality"] == "quality")
        #expect(service.value("main:settings") == ["subFontSize": 32, "theme": "sea", "aFieldFromANewerMac": 1])
        #expect(await vault.sealedSetting("main", "tmdbKey") == "shared")
    }

    @Test func aProfileOnItsOwnKeepsItsOwnMacSettings() async throws {
        let (store, _, service, vault) = unlockedVault()
        var list = [profile("main", primary: true), profile("other"), profile("alone", linked: false)]
        for (id, size) in [("main", 32), ("other", 32), ("alone", 60)] { service.put("\(id):settings", rev: 1, ["subFontSize": JSON(size)]) }
        await vault.ingest(try await service.state())
        let w = writer(store, vault, primary: "main"), device = DeviceSettings(store: store)
        #expect(await w.write(["mpvQuality": "quality"], for: "other", among: list))
        #expect(device.document(deviceSettingsOwner(list, of: "main")) == ["mpvQuality": "quality"])
        // Without a document yet it uses the shared one; its first change is its own.
        #expect(device.document(deviceSettingsOwner(list, of: "alone")) == ["mpvQuality": "quality"])
        #expect(await w.write(["mpvExtraOptions": "deband=yes"], for: "alone", among: list))
        #expect(device.document("alone") == ["mpvQuality": "quality", "mpvExtraOptions": "deband=yes"])
        #expect(device.document() == ["mpvQuality": "quality"])
        // Leaving the shared settings starts from them again; joining takes them over.
        list[2].settingsLinked = true
        await w.link("alone", true, among: list)
        #expect(service.value("alone:settings")?["subFontSize"] == 32)
        #expect(device.document(deviceSettingsOwner(list, of: "alone")) == ["mpvQuality": "quality"])
        list[2].settingsLinked = false
        await w.link("alone", false, among: list)
        #expect(device.document("alone") == ["mpvQuality": "quality"])
        device.forget("alone")
        #expect(!store.keys.contains("settings.thisMac.alone"))
    }

    @Test func thisMacsFieldsLieOverTheProfiles() {
        let out = effectiveSettings(profile: ["subFontSize": 40, "x": 1], device: ["mpvQuality": "quality", "subFontSize": 9])
        #expect(out == ["subFontSize": 40, "x": 1, "mpvQuality": "quality"])
        #expect(effectiveSettings(profile: nil, device: [:]) == macDefaultSettings)
    }

    @Test func rosterKeepsTheLinkAndTheLocks() throws {
        let doc: JSON.Object = ["profiles": [["syncId": "a", "name": "A", "extra": 1], ["syncId": "b", "name": "B", "settingsLinked": false]], "more": 2]
        #expect(parseRoster(.object(doc)).map(\.settingsLinked) == [true, false])
        let alone = try #require(setSettingsLinked(doc, syncId: "a", linked: false, now: 5))
        #expect(alone["profiles"]?.array?[0]["settingsLinked"] == false)
        #expect(alone["profiles"]?.array?[0]["extra"] == 1)
        #expect(alone["more"] == 2)
        let locked = try #require(setLockedTabs(doc, syncId: "a", tabs: ["movies"], now: 5))
        let tabs = try #require(locked["profiles"]?.array?[0]["lockedTabs"]?.object)
        #expect(tabs["movies"] == true && tabs["shows"] == false && tabs.count == lockableTabs.count)
        #expect(parseRoster(.object(locked))[0].lockedTabs == ["movies"])
        let open = try #require(setLockedTabs(locked, syncId: "a", tabs: [], now: 6))
        #expect(open["profiles"]?.array?[0]["lockedTabs"] == .null)
    }

    // MARK: The account's devices and keys

    @Test func devicesAreListedRenamedAndEnded() async throws {
        let clock = TestClock()
        let (store, secrets, service, _) = unlockedVault(now: clock.read)
        let harbor = HarborAccount(store: store, secrets: secrets, http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test")
        let s = Sessions(store: store, harbor: harbor, device: DeviceDescription(name: "Mac", app: "Harbor 2", os: "macOS"), sync: service, now: clock.read)
        service.put("account:devices", rev: 1, ["later": "kept", "sessions": ["old": ["id": "old", "name": "TV", "lastSeen": JSON(clock.now - 9), "x": 1]]])
        for _ in 0..<2 { _ = try await s.settle(try await service.state()) }
        var doc = try #require(service.value("account:devices")?.object)
        var all = doc["sessions"]!.object!
        all["new"] = ["id": "new", "name": "Phone", "lastSeen": JSON(clock.now)]
        doc["sessions"] = .object(all)
        service.put("account:devices", rev: 5, .object(doc))

        let list = await s.list(try await service.state())
        #expect(list.sessions.map(\.name) == ["Mac", "Phone", "TV"])
        #expect(list.sessions.map(\.current) == [true, false, false])
        #expect(list.sessions.map(\.endable) == [false, true, false])
        #expect(list.autoEndDays == 180)

        try await s.rename("  Study  ")
        try await s.end(["new", "old"])
        try await s.setAutoEnd(days: 30)
        try await s.setAutoEnd(days: 31)
        let after = try #require(service.value("account:devices"))
        #expect(after["later"] == "kept" && after["autoEndDays"] == 30)
        #expect(after["sessions"]?["old"]?["endedBy"] == nil && after["sessions"]?["old"]?["x"] == 1)
        #expect(after["sessions"]?["new"]?["endReason"] == "signed-out")
        let left = await s.list(try await service.state())
        #expect(left.sessions.map(\.name) == ["Study", "TV"])
        #expect(left.autoEndDays == 30)
    }

    @Test func aNewRecoveryKeyReplacesTheOld() async throws {
        let (store, secrets, service, vault) = unlockedVault()
        secrets.remove("vaultKey.acct")
        let first = try #require(try await vault.setUp())
        #expect(await vault.status() == .ready)
        #expect(try await vault.setUp() == nil, "the account has a key already")
        var doc = try #require(service.value("account:vaultkeys")?.object)
        doc["password"] = ["kid": "k", "more": 1]
        service.put("account:vaultkeys", rev: 7, .object(doc))
        let second = try #require(try await vault.newRecoveryKey())
        #expect(service.value("account:vaultkeys")?["password"] == ["kid": "k", "more": 1])
        // Another device: only the newer of the two opens it.
        store.set("acct", for: "harborUserId")
        let other = Vault(store: MemoryStore(), secrets: MemoryStore(), harbor: HarborAccount(store: store, secrets: secrets, http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test"), sync: service, now: nowMs)
        await other.ingest(try await service.state())
        #expect(await other.status() == .locked)
        #expect(await !other.unlockWithRecovery(first))
        #expect(await other.unlockWithRecovery(second))
        #expect(await other.status() == .ready)
    }

    /// A device of the account over `sync`: with its key, or as one that has yet to be given it.
    private func device(_ sync: any SyncDocs, holdsKey: Bool = true) async throws -> Vault {
        let (store, secrets, _, _) = unlockedVault()
        if !holdsKey { secrets.remove("vaultKey.acct") }
        let v = Vault(store: store, secrets: secrets, harbor: HarborAccount(store: store, secrets: secrets, http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test"), sync: sync)
        await v.ingest(try await sync.state())
        return v
    }

    private func accountKeys(_ code: String, raw: Data = testVaultKey) -> JSON {
        .object(vaultKeysDoc(raw: raw, wrapKey: Data(repeating: 1, count: 32), accountId: "acct", recoveryCode: code))
    }

    @Test func aRecoveryKeyThatLandedIsShownThoughTheAnswerWasLost() async throws {
        let service = FakeService()
        service.put("account:vaultkeys", rev: 3, accountKeys(VaultCrypto.randomCode(24)))
        let code = try #require(try await device(LosesTheAnswer(service)).newRecoveryKey())
        #expect(try await device(service, holdsKey: false).unlockWithRecovery(code))
        // One that never got there is a failure like any other, and the key there still opens it.
        let away = try await device(LosesTheAnswer(service, lands: false))
        await #expect(throws: HarborError.self) { try await away.newRecoveryKey() }
        #expect(try await device(service, holdsKey: false).unlockWithRecovery(code))
    }

    @Test func aNewRecoveryKeysLockIsToldBeforeItGoesOut() async throws {
        let service = FakeService(), told = Locked<[String]>([])
        let tell: @Sendable (String) async -> Void = { seal in told.withLock { $0.append(seal) } }
        let checks: @Sendable (JSON?) -> Void = { doc in #expect(doc?["recovery"]?["ct"]?.text == told.withLock { $0.last }) }
        service.put("account:vaultkeys", rev: 3, accountKeys(VaultCrypto.randomCode(24)))
        let holder = try await device(LosesTheAnswer(service, lands: false, before: checks)), before = await holder.recoverySeal
        #expect(before != nil && before == service.value("account:vaultkeys")?["recovery"]?["ct"]?.text)
        await #expect(throws: HarborError.self) { try await holder.newRecoveryKey(sends: tell) }
        #expect(await holder.recoverySeal == before, "it never got there")
        _ = try await holder.newRecoveryKey(sends: tell)
        #expect(await holder.recoverySeal == told.withLock { $0.last } && told.withLock { $0.count } == 2)
        let new = FakeService(), first = try await device(LosesTheAnswer(new, times: 0, before: checks), holdsKey: false)
        _ = try await first.setUp(sends: tell)
        #expect(await first.recoverySeal == told.withLock { $0.last } && told.withLock { $0.count } == 3)
    }

    @Test func aVaultThatWasSetUpIsKeptThoughTheAnswerWasLost() async throws {
        let service = FakeService(), first = try await device(LosesTheAnswer(service), holdsKey: false)
        let code = try #require(try await first.setUp())
        #expect(await first.status() == .ready)
        #expect(try await device(service, holdsKey: false).unlockWithRecovery(code))
    }

    @Test func aKeyThatIsNoLongerTheAccountsMakesNoRecoveryKey() async throws {
        let service = FakeService(), theirs = accountKeys(VaultCrypto.randomCode(24), raw: Data(repeating: 9, count: 32))
        service.put("account:vaultkeys", rev: 3, accountKeys(VaultCrypto.randomCode(24)))
        let holder = try await device(service)
        service.put("account:vaultkeys", rev: 4, theirs)
        #expect(try await holder.newRecoveryKey() == nil)
        #expect(service.value("account:vaultkeys") == theirs)
    }

    /// Another account signs in while the key is on its way.
    @Test func aKeyIsNeverKeptForAnotherAccount() async throws {
        let service = FakeService(), (store, secrets, _, _) = unlockedVault()
        service.put("account:vaultkeys", rev: 3, accountKeys(VaultCrypto.randomCode(24)))
        let harbor = HarborAccount(store: store, secrets: secrets, http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test")
        let vault = Vault(store: store, secrets: secrets, harbor: harbor, sync: LosesTheAnswer(service, times: 0) { _ in store.set("next", for: "harborUserId") })
        await vault.ingest(try await service.state())
        let before = store.string("vaultDocs")
        _ = try await vault.newRecoveryKey()
        #expect(store.string("vaultDocs") == before)
        service.put("account:vaultkeys", rev: 0, .null)
        store.set("acct", for: "harborUserId")
        _ = try await vault.setUp()
        #expect(!secrets.keys.contains("vaultKey.next"))
    }

    @Test func aNewDeviceIsHandedTheKey() async throws {
        let (store, _, service, vault) = unlockedVault()
        let harbor = HarborAccount(store: store, secrets: MemoryStore(), http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test")
        let theirs = Vault(store: MemoryStore(), secrets: MemoryStore(), harbor: harbor, sync: service, now: nowMs)
        service.put("account:vaultkeys", rev: 1, ["kid": .string(VaultCrypto.keyId(of: testVaultKey))])
        await theirs.ingest(try await service.state())
        let code = try await theirs.requestLink(name: "Study")
        #expect(try await vault.approveLink("AAAA-AAAA") == nil)
        #expect(try await vault.approveLink(VaultCrypto.formatCode(code).lowercased()) == "Study")
        #expect(try await theirs.checkLink())
        #expect(await theirs.status() == .ready)
    }

    @Test func aStremioSignOutLeavesANewerLogin() async throws {
        let (_, _, _, vault) = unlockedVault()
        #expect(try await vault.writeStremio("p", authKey: "one", user: [:]))
        #expect(try await vault.writeSealedSetting("p", "tmdbKey", "t"))
        #expect(try await vault.clearStremio("p", authKey: "other"))
        #expect(await vault.stremioKey("p") == "one")
        #expect(try await vault.clearStremio("p", authKey: "one"))
        #expect(await vault.stremioKey("p") == nil)
        #expect(await vault.sealedSetting("p", "tmdbKey") == "t")
    }
}
