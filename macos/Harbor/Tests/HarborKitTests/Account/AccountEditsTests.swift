import Foundation
import Testing
@testable import HarborKit

// AccountEdits.kt's changes, against the service in memory (FakeHarbor).
struct AccountEditsTests {
    let harbor = FakeHarbor()
    let store = MemoryStore()
    let secrets = MemoryStore()

    /// Sam signed in, the vault unlocked, and an editor over both.
    func setup() async throws -> (HarborAccount, Vault, VaultProfileSettings, AccountEdits) {
        let account = harbor.account(store: store, secrets: secrets)
        _ = try await account.signIn(username: "sam", password: "correct horse")
        secrets.set(testVaultKey.base64EncodedString(), for: "vaultKey.acct-1")
        let vault = Vault(store: store, secrets: secrets, harbor: account, sync: harbor.docs)
        let settings = VaultProfileSettings(vault: vault)
        return (account, vault, settings, AccountEdits(harbor: account, vault: vault, settings: settings, store: store))
    }

    func done(_ e: AccountEdit) -> [Profile]? { if case .done(let list, _) = e { list } else { nil } }

    @Test func profilesAreAddedAndTheFirstIsThePrimary() async throws {
        let (_, _, _, edits) = try await setup()
        let first = try #require(done(await edits.firstProfile()))
        #expect(first.map(\.name) == ["Sam"] && first[0].isPrimary)
        // An account that has profiles after all gets none added.
        #expect(done(await edits.firstProfile())?.count == 1)
        let two = try #require(done(await edits.add("Tiya", profiles: first)))
        #expect(two.map(\.name) == ["Sam", "Tiya"])
        #expect(two[1].color != two[0].color)
        #expect(await edits.add("   ", profiles: two) == .refused("Couldn't change that profile. It may have changed on another device."))
    }

    @Test func aRemovedProfilesStremioLoginGoesToWhoeverUsedIt() async throws {
        let (account, vault, _, edits) = try await setup()
        var list = try #require(done(await edits.firstProfile()))
        list = try #require(done(await edits.add("Ann", profiles: list)))
        list = try #require(done(await edits.add("Bob", profiles: list)))
        let (main, ann, bob) = (list[0], list[1], list[2])
        _ = try await account.setShareWith(ann.syncId, nil)
        list = try await account.setShareWith(bob.syncId, ann.syncId)
        #expect(try await vault.writeStremio(ann.syncId, authKey: "ann-key", user: ["email": "ann@example.invalid", "_id": "u1"]))

        // Locked (the account has a vault key this Mac lacks), the login couldn't be sealed for Bob:
        // nothing is removed.
        harbor.docs.put("account:vaultkeys", rev: 1, ["v": 1, "kid": .string(VaultCrypto.keyId(of: testVaultKey))])
        await vault.ingest(try await harbor.docs.state())
        secrets.remove("vaultKey.acct-1")
        let locked = await edits.remove(ann, active: main, profiles: list)
        #expect(locked == .refused("Others use Ann's Stremio account. Unlock this Mac first, so it can be passed on"))
        secrets.set(testVaultKey.base64EncodedString(), for: "vaultKey.acct-1")
        #expect(await vault.status() == .ready)

        let removed = await edits.remove(ann, active: main, profiles: list)
        guard case .done(let after, let passed) = removed else { Issue.record("\(removed)"); return }
        #expect(after.map(\.name) == ["Sam", "Bob"])
        #expect(after[1].shareWith == nil)
        #expect(passed == PassedLogin(heir: bob.syncId, authKey: "ann-key"))
        #expect(await vault.stremioLogin(bob.syncId)?.authKey == "ann-key")
    }

    @Test func withoutALoginTheAddonsArePassedOn() async throws {
        let (account, vault, _, edits) = try await setup()
        var list = try #require(done(await edits.firstProfile()))
        list = try #require(done(await edits.add("Ann", profiles: list)))
        list = try #require(done(await edits.add("Bob", profiles: list)))
        let (main, ann, bob) = (list[0], list[1], list[2])
        _ = try await account.setShareWith(ann.syncId, nil)
        list = try await account.setShareWith(bob.syncId, ann.syncId)
        let addon = AddonEntry(url: "https://addon.example.invalid/manifest.json", id: "ex", name: "Example", order: 0)
        #expect(try await vault.recordAddons(ann.syncId, before: [], after: [addon]))
        #expect(done(await edits.remove(ann, active: main, profiles: list)) != nil)
        #expect(await vault.addons(bob.syncId) == [addon])
    }

    @Test func onlyTheRightProfilesMayRemoveOrDelete() async throws {
        let (_, _, _, edits) = try await setup()
        var list = try #require(done(await edits.firstProfile()))
        list = try #require(done(await edits.add("Tiya", profiles: list)))
        #expect(await edits.remove(list[0], active: list[1], profiles: list) == .ignored)
        #expect(await edits.deleteAccount(password: "correct horse", active: list[1], profiles: list) == .ignored)
        // The primary can't remove itself, nor the profile that is on.
        #expect(await edits.remove(list[0], active: list[0], profiles: list) != .ignored)
        #expect(done(await edits.remove(list[0], active: list[0], profiles: list)) == nil)
    }

    @Test func privilegesFollowThePrimarysSettings() async throws {
        let (_, _, settings, edits) = try await setup()
        var list = try #require(done(await edits.firstProfile()))
        list = try #require(done(await edits.add("Tiya", profiles: list)))
        let (main, tiya) = (list[0], list[1])
        #expect(await edits.privileges(list) == .default)
        #expect(await !edits.allows(.addProfiles, active: tiya, profiles: list))
        // Only who may change permissions does.
        #expect(await !edits.setPrivilege("canAddProfiles", true, active: tiya, profiles: list))
        #expect(await edits.setPrivilege("canAddProfiles", true, active: main, profiles: list))
        #expect(await edits.allows(.addProfiles, active: tiya, profiles: list))
        let sent = try #require(await settings.read(main.syncId)?[SecondaryPrivileges.setting])
        #expect(sent["canAddProfiles"] == true && sent["canSignOutRoot"] == false)
        #expect(store.string("privileges.acct-1") != nil)
    }

    @Test func anAccountMadeHereNeverSendsThePassword() async throws {
        let account = harbor.account(store: store, secrets: secrets)
        let vault = Vault(store: store, secrets: secrets, harbor: account, sync: harbor.docs)
        let edits = AccountEdits(harbor: account, vault: vault, settings: VaultProfileSettings(vault: vault), store: store)
        #expect(await edits.createAccount(username: "sam", password: "short", again: "short") == .refused("Your password needs to be at least 8 characters."))
        #expect(harbor.http.sent.isEmpty)
        let arrived = Locked(false)
        let made = await edits.createAccount(username: " sam ", password: "correct horse", again: "correct horse", arrived: { arrived.withLock { $0 = true } })
        guard case .made(let code, let profiles) = made else { Issue.record("\(made)"); return }
        #expect(code == "RC")
        #expect(profiles?.map(\.name) == ["sam"])
        #expect(arrived.withLock { $0 })
        #expect(harbor.docs.value("account:vaultkeys") != nil)
        // The key the password unlocks, as at the next pull.
        await vault.ingest(try await harbor.docs.state())
        #expect(await vault.status() == .ready)
        for r in harbor.http.sent { #expect(!r.bodyText.contains("correct horse")) }
    }

    @Test func aDeletedAccountNamesWhatToForget() async throws {
        let (_, _, _, edits) = try await setup()
        let list = try #require(done(await edits.firstProfile()))
        #expect(await edits.deleteAccount(password: "wrong", active: list[0], profiles: list) == .refused("That password isn't right. Try again."))
        #expect(await edits.deleteAccount(password: "correct horse", active: list[0], profiles: list) == .deleted(gone: [list[0].syncId, "acct-1"]))
    }
}
