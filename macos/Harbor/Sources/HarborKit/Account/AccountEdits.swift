import Foundation

// What Account & profiles changes (AccountEdits.kt): the household's profiles on the roster, what
// other profiles may do, and a Harbor account made on this Mac. The TV's on-screen state (`note`,
// `working`, `attempt`) is the caller's: each change returns what happened, with the words to show
// when it didn't go through. One change at a time; a second asked for meanwhile is `.ignored`.

public enum AccountEdit: Sendable, Equatable {
    /// The roster as sent. `passedOn`: a Stremio login another profile took over from one removed;
    /// the caller passes the removed profile's progress on to it (AppModel.loginPassedOn).
    case done([Profile], passedOn: PassedLogin? = nil)
    /// Not done; the words to show.
    case refused(String)
    /// Another change was still on its way, or this profile may not make it.
    case ignored
}

public struct PassedLogin: Sendable, Equatable {
    public let heir: String
    public let authKey: String
}

public enum AccountMade: Sendable, Equatable {
    /// `recoveryCode`: shown once; "" when the service sent none. `profiles`: the roster with the
    /// account's first profile, nil when it couldn't be made now.
    case made(recoveryCode: String, profiles: [Profile]?)
    case refused(String)
    case ignored
}

public enum AccountDeleted: Sendable, Equatable {
    /// The account is gone. The caller signs this Mac out (erasing what it parked) and forgets
    /// these profiles, the account's own id among them.
    case deleted(gone: Set<String>)
    case refused(String)
    case ignored
}

public actor AccountEdits {
    private let harbor: HarborAccount
    private let vault: Vault
    private let settings: ProfileSettingsStore
    private let store: Store
    private let now: @Sendable () -> Int
    private var working = false

    public init(harbor: HarborAccount, vault: Vault, settings: ProfileSettingsStore, store: Store, now: @escaping @Sendable () -> Int = nowMs) {
        self.harbor = harbor; self.vault = vault; self.settings = settings; self.store = store; self.now = now
    }

    // MARK: Who may do what

    private func localKey() -> String { "privileges.\(harbor.accountId ?? "null")" }

    /// The account was deleted.
    public func forgetPrivileges(_ account: String) { store.remove("privileges.\(account)") }

    /// The primary's privileges for the others. Its settings document says, once it carries them;
    /// until then what was last set on this Mac.
    public func privileges(_ profiles: [Profile]) async -> SecondaryPrivileges {
        if let main = profiles.first(where: \.isPrimary), let synced = await settings.read(main.syncId),
           synced[SecondaryPrivileges.setting]?.object != nil {
            return .from(synced)
        }
        let local = store.string(localKey()).flatMap { try? JSON(parsing: $0) }?.object
        return .from(local.map { [SecondaryPrivileges.setting: .object($0)] })
    }

    public func allows(_ what: Capability, active: Profile?, profiles: [Profile]) async -> Bool {
        Permissions.allows(active, await privileges(profiles), what)
    }

    /// Whether the profile that is on sees `topic` in Settings.
    public func topicShown(_ topic: SettingsTopic, active: Profile?, profiles: [Profile]) async -> Bool {
        Permissions.topicShown(active, await privileges(profiles), topic)
    }

    /// Kept here at once, then sent with the primary's settings. False when only this Mac has it.
    @discardableResult
    public func setPrivilege(_ field: String, _ on: Bool, active: Profile?, profiles: [Profile]) async -> Bool {
        guard let main = profiles.first(where: \.isPrimary), await allows(.permissions, active: active, profiles: profiles) else { return false }
        let stored = await settings.read(main.syncId)?[SecondaryPrivileges.setting]?.object
        let next = await privileges(profiles).with(field, on).json(kept: stored)
        store.set(JSON.object(next).serialized, for: localKey())
        let saved = await settings.write(main.syncId, [SecondaryPrivileges.setting: .object(next)])
        if !saved { Log.account.warning("privileges kept on this Mac only") }
        return saved
    }

    // MARK: Profiles

    /// Sends `edit` (the roster and the time) and returns what was sent.
    public func change(_ edit: @escaping @Sendable (JSON.Object, Int) -> JSON.Object?) async -> AccountEdit {
        guard begin() else { return .ignored }
        defer { working = false }
        return await send(edit)
    }

    private func begin() -> Bool {
        if working { return false }
        working = true
        return true
    }

    private func send(_ edit: @escaping @Sendable (JSON.Object, Int) -> JSON.Object?) async -> AccountEdit {
        let now = now
        do {
            guard let list = try await harbor.editRoster({ edit($0, now()) }) else {
                return .refused(trKey("Couldn't change that profile. It may have changed on another device."))
            }
            return .done(list)
        } catch {
            return .refused((error as? HarborError)?.message ?? trKey("Couldn't save the change. Try again."))
        }
    }

    /// The new profile, whole in one change.
    public func add(_ draft: ProfileDraft, id: String = newSyncId()) async -> AccountEdit {
        await change { v, now in addProfile(v, syncId: id, draft, now: now) }
    }

    /// Hands the primary role to `p` (primary-handover.ts). First what it needs of its own, which changes nothing
    /// until it has the role; then the role; the sign-ins last, once nothing can fail any more.
    public func makePrimary(_ p: Profile, trackers: Trackers, active: Profile?, profiles: [Profile]) async -> AccountEdit {
        guard let old = profiles.first(where: \.isPrimary), old.syncId != p.syncId, !p.kid, await allows(.otherProfiles, active: active, profiles: profiles), begin() else { return .ignored }
        defer { working = false }
        let failed = AccountEdit.refused(trKey("Couldn't save the change. Try again."))
        var theirs: [String: String] = [:], own: [String: String] = [:], borrowed: Set<String> = []
        for f in keyFields {
            theirs[f] = await vault.sealedSetting(old.syncId, f)
            own[f] = await vault.sealedSetting(p.syncId, f)
            if await trackers.borrows(p.syncId, f) { borrowed.insert(f) }
        }
        let keys = KeyHandover(keyFields, borrows: borrowed.contains, theirs: { theirs[$0] }, own: { own[$0] })
        for (field, value) in keys.write.sorted(by: { $0.key < $1.key }) {
            guard (try? await vault.writeSealedSetting(p.syncId, field, value)) == true else { return failed }
        }
        let grants = await settings.read(old.syncId)?[SecondaryPrivileges.setting]
        if let grants, await settings.read(p.syncId)?[SecondaryPrivileges.setting] != grants {
            guard await settings.write(p.syncId, [SecondaryPrivileges.setting: grants]) else { return failed }
        }
        let result = await send { v, now in setPrimary(v, syncId: p.syncId, now: now) }
        if case .done = result { await trackers.handOver(from: old.syncId, to: p.syncId, differ: keys.differ) }
        return result
    }

    /// Removes `p`. Others using the Stremio login it holds get it first, sealed for the one taking
    /// it over; with no login, the addons Harbor keeps with it. The caller forgets `p` on `.done`.
    public func remove(_ p: Profile, active: Profile?, profiles: [Profile]) async -> AccountEdit {
        guard await allows(.otherProfiles, active: active, profiles: profiles) else { return .ignored }
        let activeId = active?.syncId
        let heir = loginHeir(profiles, p.syncId)
        let removal: @Sendable (JSON.Object, Int) -> JSON.Object? = { v, now in removeProfile(v, syncId: p.syncId, active: activeId, heir: heir, now: now) }
        guard let heir else { return await change(removal) }
        if await vault.status() == .locked {
            #if os(iOS)
            return .refused(tr("Others use {name}'s Stremio account. Unlock this device first, so it can be passed on", ["name": p.name]))
            #else
            return .refused(tr("Others use {name}'s Stremio account. Unlock this Mac first, so it can be passed on", ["name": p.name]))
            #endif
        }
        guard begin() else { return .ignored }
        defer { working = false }
        guard let login = await vault.stremioLogin(p.syncId) else {
            // No Stremio account: the addons the others use are the ones Harbor keeps with this profile.
            let addons = await vault.addons(p.syncId)
            if !addons.isEmpty {
                let passed = (try? await vault.recordAddons(heir, before: [], after: addons)) ?? false
                if !passed { return .refused(tr("Couldn't pass on {name}'s addons. Try again.", ["name": p.name])) }
            }
            return await send(removal)
        }
        let sealed = (try? await vault.writeStremio(heir, authKey: login.authKey, user: login.user)) ?? false
        if !sealed { return .refused(tr("Couldn't pass on {name}'s Stremio account. Try again.", ["name": p.name])) }
        let result = await send(removal)
        guard case .done(let list, _) = result else { return result }
        return .done(list, passedOn: PassedLogin(heir: heir, authKey: login.authKey))
    }

    /// The account's first profile, named after the account, for an account with none. One that
    /// has profiles after all (a roster that didn't arrive) gets nothing added: its own are taken.
    public func firstProfile() async -> AccountEdit {
        guard let name = harbor.username else { return .ignored }
        return await change { v, now in
            parseRoster(.object(v)).isEmpty ? addProfile(v, syncId: newSyncId(), name: name, colour: freeColour(taken: []), avatar: nil, now: now) : v
        }
    }

    // MARK: A new Harbor account

    /// Makes the account; the password stays here, as at sign-in. `leaving`: waits for a sign-out
    /// still under way; `arrived`: what a sign-in does next (DeviceOwner.arrive and the like).
    public func createAccount(
        username: String, password: String, again: String,
        leaving: @Sendable () async -> Void = {}, arrived: @Sendable () async -> Void = {}
    ) async -> AccountMade {
        let name = username.trimmed
        if let problem = signupProblem(username: name, password: password, again: again) { return .refused(problem) }
        guard begin() else { return .ignored }
        defer { working = false }
        do {
            await leaving()
            let made = try await harbor.register(username: name, password: password)
            await arrived()
            await vault.rememberPasswordKey(made.wrapKey)
            // As the Mac's first pull after sign-up: a new vault key, locked with the password.
            if let account = harbor.accountId {
                do {
                    let doc = await Task.detached {
                        vaultKeysDoc(raw: VaultCrypto.newVaultKey(), wrapKey: made.wrapKey, accountId: account,
                                     recoveryCode: VaultCrypto.randomCode(VaultCrypto.recoveryCodeLength))
                    }.value
                    _ = try await harbor.createVaultKeys(doc)
                } catch {
                    Log.account.warning("vault not set up at sign-up: \(Log.kind(error), privacy: .public)")
                }
            }
            // Who's watching needs someone on the new account; the name can be changed in Settings.
            let now = now()
            var profiles: [Profile]?
            do {
                profiles = try await harbor.editRoster { v in
                    parseRoster(.object(v)).isEmpty ? addProfile(v, syncId: newSyncId(), name: name, colour: freeColour(taken: []), avatar: nil, now: now) : nil
                }
            } catch {
                Log.account.warning("first profile not made: \(Log.kind(error), privacy: .public)")
            }
            return .made(recoveryCode: made.recoveryCode ?? "", profiles: profiles)
        } catch is CancellationError {
            return .ignored
        } catch {
            return .refused((error as? HarborError)?.message ?? trKey("Couldn't make the account. Try again."))
        }
    }

    /// Deletes the Harbor account for good.
    public func deleteAccount(password: String, active: Profile?, profiles: [Profile]) async -> AccountDeleted {
        guard await allows(.deleteAccount, active: active, profiles: profiles), begin() else { return .ignored }
        defer { working = false }
        do {
            try await harbor.deleteAccount(password: password)
            // The account's id too: what is kept for the account itself goes with its profiles.
            var gone = Set(profiles.map(\.syncId))
            if let account = harbor.accountId { gone.insert(account) }
            return .deleted(gone: gone)
        } catch is CancellationError {
            return .ignored
        } catch {
            return .refused((error as? HarborError).map(passwordMessage) ?? trKey("Couldn't delete the account. Try again."))
        }
    }
}
