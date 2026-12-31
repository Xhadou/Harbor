import Foundation
import Synchronization
import Testing
@testable import HarborKit

/// The vault: what the Mac and the TV sealed opens here, what is sealed here opens there, and a
/// write keeps every field it doesn't know (AdoptStremioTest.kt, HarborLibraryTest.kt, the vault
/// parts of ProfileSettingsTest.kt, and the documents' round trips).
struct VaultTests {
    private let profile = "p1"
    private let user: JSON.Object = ["_id": "u1", "email": "a@b.c"]

    /// The plain payload of what the service holds for `key`, opened as another device would.
    private func opened(_ service: FakeService, _ key: String, account: String = "acct") throws -> JSON.Object {
        let sealed = try #require(service.value(key)?.object)
        let (syncId, section) = (key.substringBefore(":"), String(key.split(separator: ":", maxSplits: 1)[1]))
        let context = section == "vault" ? "\(account)|\(syncId)" : "\(account)|\(syncId)|\(section)"
        #expect(sealed["v"] == .number("2"))
        let text = try #require(VaultCrypto.openVault(testVaultKey, context: context, kid: sealed["kid"]!.text!, iv: sealed["iv"]!.text!, ct: sealed["ct"]!.text!))
        let value = try #require(try JSON(parsing: text).object)
        if section == "vault" { return value }
        // Every other section is packed: `{ z: base64(gzip(json)) }`, as sealed-section.ts packs it.
        #expect(value.keys == ["z"])
        let zipped = try #require(Data(base64Encoded: value["z"]!.text!))
        let inner = try #require(VaultCrypto.gunzip(zipped))
        return try #require(try JSON(parsing: inner).object)
    }

    /// A document sealed by another device, with fields this build doesn't know.
    private func sealedByAnother(_ payload: JSON.Object, context: String, packed: Bool) -> JSON {
        let plain = JSON.object(payload).serialized
        let text = packed ? JSON.object(["z": .string(VaultCrypto.gzip(plain).base64EncodedString())]).serialized : plain
        return VaultCrypto.sealVault(testVaultKey, context: context, plain: text)
    }

    // MARK: Stremio sign-in (AdoptStremioTest.kt)

    @Test func sealsWhenTheProfileHasNone() async throws {
        let (_, _, service, vault) = unlockedVault()
        #expect(try await vault.adoptStremio(profile, authKey: "key-tv", user: user))
        #expect(service.writes == ["\(profile):vault"])
        #expect(await vault.stremioKey(profile) == "key-tv")
    }

    @Test func keepsALoginTheProfileHas() async throws {
        let (_, _, service, vault) = unlockedVault()
        #expect(try await vault.writeStremio(profile, authKey: "key-mac", user: user))
        service.clearWrites()
        #expect(try await vault.adoptStremio(profile, authKey: "key-tv", user: user))
        #expect(service.writes.isEmpty)
        #expect(await vault.stremioKey(profile) == "key-mac")
    }

    @Test func keepsOtherSealedFields() async throws {
        let (_, _, _, vault) = unlockedVault()
        #expect(try await vault.writeSealedSetting(profile, "tmdbKey", "t1"))
        #expect(try await vault.adoptStremio(profile, authKey: "key-tv", user: user))
        #expect(await vault.sealedSetting(profile, "tmdbKey") == "t1")
        #expect(await vault.stremioKey(profile) == "key-tv")
        let login = try #require(await vault.stremioLogin(profile))
        #expect(login.user == user)
    }

    // MARK: Sealed settings (ProfileSettingsTest.kt)

    @Test func sealedKeyRoundTrip() async throws {
        let (_, _, service, vault) = unlockedVault()
        #expect(try await vault.writeSealedSetting(profile, "tmdbKey", "abc123"))
        #expect(await vault.sealedSetting(profile, "tmdbKey") == "abc123")
        // Sealed as the Mac seals the profile vault: bound to account and profile, not packed.
        #expect(try opened(service, "\(profile):vault")["settings"] == ["tmdbKey": "abc123"])
        // A second key keeps the first; clearing one leaves the other.
        #expect(try await vault.writeSealedSetting(profile, "omdbKey", "xyz"))
        #expect(try await vault.writeSealedSetting(profile, "tmdbKey", nil))
        #expect(await vault.sealedSetting(profile, "tmdbKey") == nil)
        #expect(await vault.sealedSetting(profile, "omdbKey") == "xyz")
        // The same value again sends nothing; the last key cleared drops `settings` altogether.
        service.clearWrites()
        #expect(try await vault.writeSealedSetting(profile, "omdbKey", "xyz"))
        #expect(service.writes.isEmpty)
        #expect(try await vault.writeSealedSetting(profile, "omdbKey", " "))
        #expect(try opened(service, "\(profile):vault")["settings"] == nil)
    }

    // MARK: Round trips: what another device wrote survives a write here

    @Test func theProfileVaultKeepsWhatThisBuildDoesntKnow() async throws {
        let (_, _, service, vault) = unlockedVault()
        let theirs: JSON.Object = [
            "stremio": ["authKey": "AK", "user": ["_id": "u1", "extra": 1]],
            "settings": ["tmdbKey": "t0", "aKeyFromANewerMac": "kept"],
            "signins": ["harbor.letterboxd.session.v1": ["t": 9, "v": "lb"]],
            "somethingNew": [1, 2, ["deep": true]],
        ]
        service.put("\(profile):vault", rev: 3, sealedByAnother(theirs, context: "acct|\(profile)", packed: false))
        await vault.ingest(try await service.state())
        #expect(await vault.stremioKey(profile) == "AK")
        #expect(try await vault.writeSealedSetting(profile, "omdbKey", "o1"))
        #expect(try await vault.writePin(profile, SharedPin(t: 10, hash: pinHash("1234"))))
        #expect(try await vault.writeSignins(profile, mine: ["harbor.trakt.session.v1": SigninEntry(t: 5, v: "tr")], choices: ["tmdbKey": SigninEntry(t: 6, v: "own")]))
        #expect(service.rev("\(profile):vault") == 6)
        let now = try opened(service, "\(profile):vault")
        #expect(now["stremio"] == theirs["stremio"])
        #expect(now["somethingNew"] == theirs["somethingNew"])
        #expect(now["settings"] == ["tmdbKey": "t0", "aKeyFromANewerMac": "kept", "omdbKey": "o1"])
        #expect(now["signins"] == ["harbor.letterboxd.session.v1": ["t": 9, "v": "lb"], "harbor.trakt.session.v1": ["t": 5, "v": "tr"]])
        #expect(now["sources"] == ["tmdbKey": ["t": 6, "v": "own"]])
        #expect(now["pin"] == ["t": 10, "v": .string(pinHash("1234"))])
    }

    @Test func thePackedSectionsKeepWhatThisBuildDoesntKnow() async throws {
        let (_, _, service, vault) = unlockedVault()
        let library: JSON.Object = [
            "owners": ["items": ["tt9": ["t": 1, "v": ["on": true, "t": 1]]], "gone": [:]],
            "aStoreFromANewerMac": ["items": ["x": ["t": 1, "v": "y"]], "gone": [:]],
            "v": 3,
        ]
        let watching: JSON.Object = ["cw": ["items": [:], "gone": [:]], "resume": ["items": [:], "gone": [:]], "extra": "kept"]
        let watched: JSON.Object = ["episodes": ["items": [:], "gone": [:]], "flags": ["items": ["tt5": ["t": 1]], "gone": [:]], "extra": "kept"]
        for (section, payload) in [("sealed.library", library), ("sealed.watching", watching), ("sealed.watched", watched)] {
            service.put("\(profile):\(section)", rev: 1, sealedByAnother(payload, context: "acct|\(profile)|\(section)", packed: true))
        }
        await vault.ingest(try await service.state())
        #expect(await vault.owners(profile)["tt9"] == OwnerRecord(on: true, t: 1))
        #expect(await vault.watchedMarks(profile).movies == ["tt5"])

        #expect(try await vault.recordOwnership(profile, ids: ["tt1"], on: true, t: 50))
        #expect(try await vault.recordWatched(profile, id: "tt2", season: 1, episode: 3))
        let cw: JSON.Object = ["id": "tt3", "type": "movie", "name": "Film", "positionMs": 60_000, "durationMs": 6_000_000, "t": 70]
        #expect(try await vault.recordWatching(profile, cw: cw, resumeKey: "tt3", resume: ["positionMs": 60_000, "t": 70], finishedMovie: false))

        let lib = try opened(service, "\(profile):sealed.library")
        #expect(lib["aStoreFromANewerMac"] == library["aStoreFromANewerMac"])
        #expect(lib["v"] == 3)
        #expect(lib["owners"]?["items"]?["tt9"] == library["owners"]?["items"]?["tt9"])
        #expect(lib["owners"]?["items"]?["tt1"]?["v"] == ["on": true, "t": 50])
        #expect(try opened(service, "\(profile):sealed.watching")["extra"] == "kept")
        let w = try opened(service, "\(profile):sealed.watched")
        #expect(w["extra"] == "kept")
        #expect(w["flags"] == watched["flags"])
        #expect(await vault.watchedMarks(profile).episodes == ["tt2|1|3"])
        #expect(await vault.privateContinue(profile, point: { _ in nil }).map(\.id) == ["tt3"])
        #expect(await vault.privatePlaces(profile).first?.state?.timeOffset == 60_000)
    }

    @Test func aShowsEpisodesAreMarkedTogether() async throws {
        let (_, _, _, vault) = unlockedVault()
        let both = [SeasonEpisode(season: 1, episode: 1), SeasonEpisode(season: 1, episode: 2)]
        #expect(try await vault.recordEpisodes(profile, id: "tt2", both, on: true))
        #expect(await vault.watchedMarks(profile).episodes == ["tt2|1|1", "tt2|1|2"])
        #expect(try await vault.recordEpisodes(profile, id: "tt2", both, on: false))
        #expect(await vault.watchedMarks(profile).episodes.isEmpty)
    }

    @Test func whatTheMacSealedOpensHere() async throws {
        // The documents and recovery key src/lib/profile-sync/vault-crypto.ts made.
        let fx = try fixture("vault-fixtures")
        let account = fx["account"]!.string!
        let store = MemoryStore(["harborUserId": account])
        let harbor = HarborAccount(store: store, secrets: MemoryStore(), http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test")
        let service = FakeService()
        service.put("account:vaultkeys", rev: 1, ["kid": fx["kid"]!, "recovery": fx["recovery"]!["wrap"]!])
        service.put("SYNC1:vault", rev: 1, fx["vault"]!["sealed"]!)
        service.put("SYNC1:sealed.library", rev: 1, fx["packed"]!["sealed"]!)
        service.put("SYNC1:sealed.other", rev: 1, ["ignored": true])
        let vault = Vault(store: store, secrets: MemoryStore(), harbor: harbor, sync: service)
        await vault.ingest(try await service.state())
        #expect(await vault.status() == .locked)
        #expect(await vault.stremioKey("SYNC1") == nil)
        #expect(await !vault.unlockWithRecovery("not a code"))
        #expect(await vault.unlockWithRecovery(VaultCrypto.formatCode(fx["recovery"]!["code"]!.string!).lowercased()))
        #expect(await vault.status() == .ready)
        #expect(await vault.stremioKey("SYNC1") == "AK-test")
        #expect(await vault.owners("SYNC1")["tt1"] == OwnerRecord(on: true, t: 5))
        // Only the vault's own documents are kept.
        #expect(try JSON(parsing: store.string("vaultDocs")!).object?["SYNC1:sealed.other"] == nil)
    }

    // MARK: The library of a profile without a Stremio login (HarborLibraryTest.kt)

    private let film = Meta(id: "tmdb:1", type: "movie", name: "Film", poster: "p", imdbId: "tt1")
    private func url(_ id: String) -> String { "https://\(id).example/manifest.json" }
    private func entry(_ id: String, _ order: Int) -> AddonEntry { AddonEntry(url: url(id), id: id, name: id.uppercased(), order: order) }

    @Test func anotherDeviceReadsWhatThisOneSealed() async throws {
        let (_, _, service, tv) = unlockedVault()
        #expect(try await tv.recordTitle("p1", meta: film, forms: ["tmdb:1", "tt1"], on: true))
        #expect(try await tv.recordAddons("p1", before: [], after: [entry("a", 0)]))
        #expect(try await tv.recordOwnership("p1", ids: ["tt9"], on: true, t: 5))
        #expect(!service.value("p1:sealed.library")!.serialized.contains("example"))
        let other = unlockedVault(service: service).vault
        await other.ingest(try await service.state())
        #expect(await other.titles("p1").map(\.item.id) == ["tt1"])
        #expect(await other.addons("p1").map(\.url) == [url("a")])
        #expect(await other.owners("p1")["tt9"]?.on == true)
        #expect(await other.titles("p2").isEmpty)
        #expect(try await other.recordCarried("p1", titles: ["tt1", "tmdb:1"], addons: [url("a")]))
        #expect(await other.titles("p1").isEmpty)
        #expect(await other.addons("p1").isEmpty)
    }

    @Test func aLockedMacSavesNothing() async throws {
        let store = MemoryStore(["harborUserId": "acct"])
        let harbor = HarborAccount(store: store, secrets: MemoryStore(), http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test")
        let service = FakeService()
        let locked = Vault(store: store, secrets: MemoryStore(), harbor: harbor, sync: service)
        #expect(await locked.status() == .off)
        #expect(try await !locked.recordTitle("p1", meta: film, forms: ["tt1"], on: true))
        #expect(try await !locked.writeSealedSetting("p1", "tmdbKey", "k"))
        #expect(await locked.titles("p1").isEmpty)
        #expect(service.writes.isEmpty)
    }

    @Test func aDocumentThisKeyCantOpenIsNeverWrittenOver() async throws {
        let (_, _, service, vault) = unlockedVault()
        let foreign = VaultCrypto.sealVault(VaultCrypto.newVaultKey(), context: "acct|\(profile)", plain: "{}")
        service.put("\(profile):vault", rev: 2, foreign)
        #expect(try await !vault.writeSealedSetting(profile, "tmdbKey", "k"))
        #expect(service.value("\(profile):vault") == foreign)
    }

    @Test func aConflictIsMergedAndAPersistentOneGivesUp() async throws {
        let (_, _, service, vault) = unlockedVault()
        #expect(try await vault.writeSealedSetting(profile, "tmdbKey", "one"))
        // Another device wrote meanwhile: the write is made again on top of theirs.
        let theirs: JSON.Object = ["settings": ["tmdbKey": "one", "omdbKey": "theirs"]]
        service.put("\(profile):vault", rev: 7, sealedByAnother(theirs, context: "acct|\(profile)", packed: false))
        #expect(try await vault.writeSealedSetting(profile, "mdblistKey", "mine"))
        #expect(try opened(service, "\(profile):vault")["settings"] == ["tmdbKey": "one", "omdbKey": "theirs", "mdblistKey": "mine"])
        #expect(service.rev("\(profile):vault") == 8)

        final class Refusing: SyncDocs {
            func state() async throws -> [JSON] { [] }
            func push(_ key: String, baseRev: Int, value: JSON?) async throws -> JSON.Object? { ["key": .string(key), "rev": 99, "value": nil] }
        }
        let refusing = Vault(store: MemoryStore(["harborUserId": "acct"]), secrets: MemoryStore(["vaultKey.acct": testVaultKey.base64EncodedString()]),
                             harbor: HarborAccount(store: MemoryStore(["harborUserId": "acct"]), secrets: MemoryStore(), http: StubHTTP { _ in throw Unreachable() }),
                             sync: Refusing())
        await #expect(throws: HarborError.self) { try await refusing.writeSealedSetting(profile, "tmdbKey", "k") }
    }

    /// One changed setting goes into what the account holds at that moment, whole, numbers and shortcuts too: what was
    /// read here earlier is never sent back over it, also when another device is a moment quicker.
    @Test func aChangedSettingIsPutIntoWhatTheAccountHoldsNow() async throws {
        final class Racing: SyncDocs {
            let service = FakeService(), other: Mutex<JSON.Object?>
            init(_ other: JSON.Object) { self.other = Mutex(other) }
            func state() async throws -> [JSON] { try await service.state() }
            func push(_ key: String, baseRev: Int, value: JSON?) async throws -> JSON.Object? {
                if let theirs = other.withLock({ let o = $0; $0 = nil; return o }) { service.put(key, rev: baseRev + 1, .object(theirs)) }
                return try await service.push(key, baseRev: baseRev, value: value)
            }
        }
        let had = applied(macDefaultSettings, ["subFontSize": 40, "hotkeys": ["togglePlay": "k"], "instantPlay": true])
        let theirs = applied(had, ["instantPlay": false, "seekForwardStepSec": 30, "newerThanThisBuild": 7])
        let sync = Racing(theirs), account = MemoryStore(["harborUserId": "acct"])
        sync.service.put("\(profile):settings", rev: 1, .object(had))
        let vault = Vault(store: account, secrets: MemoryStore(), harbor: HarborAccount(store: account, secrets: MemoryStore(), http: StubHTTP { _ in throw Unreachable() }), sync: sync)
        #expect(await VaultProfileSettings(vault: vault).write(profile, ["blurEpisodes": true]))
        let sent = try #require(sync.service.value("\(profile):settings")?.object)
        #expect(sent == applied(theirs, ["blurEpisodes": true]))
        #expect(sent.count == macDefaultSettings.count + 1 && sync.service.rev("\(profile):settings") == 3)
    }

    // MARK: PINs

    @Test func aPinTravelsAndAnOlderOneDoesntWin() async throws {
        let (_, _, service, vault) = unlockedVault()
        #expect(await vault.pin(profile) == nil)
        #expect(try await vault.writePin(profile, SharedPin(t: 10, hash: pinHash("1111"))))
        service.clearWrites()
        #expect(try await vault.writePin(profile, SharedPin(t: 5, hash: pinHash("2222"))))
        #expect(service.writes.isEmpty)
        #expect(await vault.pin(profile) == SharedPin(t: 10, hash: pinHash("1111")))
    }

    @Test func aParentPinIsClearedEverywhere() async throws {
        let (_, _, service, vault) = unlockedVault()
        let theirs: JSON.Object = ["parentPin": ["t": 100, "v": .string(pinHash("9999"))]]
        service.put("kid:vault", rev: 1, sealedByAnother(theirs, context: "acct|kid", packed: false))
        await vault.ingest(try await service.state())
        #expect(await vault.parentPin("kid") == pinHash("9999"))
        #expect(try await vault.clearParentPin("kid", now: 50))
        #expect(await vault.parentPin("kid") == nil)
        #expect(try opened(service, "kid:vault")["parentPin"] == ["t": 101, "v": nil])
        service.clearWrites()
        // Already off: nothing to send, which is not a failure.
        #expect(try await vault.clearParentPin("kid", now: 200))
        #expect(service.writes.isEmpty)
    }

    @Test func aChildsTwoPinsGoTogetherAndLeaveTheRestAlone() async throws {
        let (_, _, service, vault) = unlockedVault()
        let theirs: JSON.Object = ["pin": ["t": 300, "v": .string(pinHash("4444"))], "signins": ["x": 1]]
        service.put("kid:vault", rev: 1, sealedByAnother(theirs, context: "acct|kid", packed: false))
        await vault.ingest(try await service.state())
        let hash = pinHash("7777")
        #expect(try await vault.writeKidPins("kid", parent: SharedPin(t: 200, hash: hash), own: SharedPin(t: 200, hash: hash)))
        // The way in was changed later on another device, so that one stays.
        #expect(await vault.sharedParentPin("kid") == SharedPin(t: 200, hash: hash))
        #expect(await vault.pin("kid") == SharedPin(t: 300, hash: pinHash("4444")))
        #expect(try opened(service, "kid:vault")["signins"] == ["x": 1])
        service.clearWrites()
        #expect(try await vault.writeKidPins("kid", parent: SharedPin(t: 100, hash: nil), own: nil))
        #expect(service.writes.isEmpty)
    }

    // MARK: Sign-ins

    @Test func signinsAreReadAndOnlyNewerOnesWritten() async throws {
        let (_, _, service, vault) = unlockedVault()
        let theirs: JSON.Object = ["signins": ["a": ["t": 10, "v": "theirs"], "b": ["t": "20", "v": nil], "c": ["v": "no time"]]]
        service.put("\(profile):vault", rev: 1, sealedByAnother(theirs, context: "acct|\(profile)", packed: false))
        await vault.ingest(try await service.state())
        #expect(await vault.signins(profile) == ["a": SigninEntry(t: 10, v: "theirs"), "b": SigninEntry(t: 20, v: nil)])
        service.clearWrites()
        #expect(try await vault.writeSignins(profile, mine: ["a": SigninEntry(t: 9, v: "older")], choices: [:]))
        #expect(service.writes.isEmpty)
        #expect(try await vault.writeSignins(profile, mine: ["a": SigninEntry(t: 11, v: "newer")], choices: [:]))
        #expect(await vault.signins(profile)["a"] == SigninEntry(t: 11, v: "newer"))
    }

    // MARK: Keys: the password, linking another device, signing out

    @Test func thePasswordUnlocksAtTheNextPull() async throws {
        let raw = VaultCrypto.newVaultKey()
        let wrapKey = Data(repeating: 9, count: 32)
        let service = FakeService()
        service.put("account:vaultkeys", rev: 1, .object(vaultKeysDoc(raw: raw, wrapKey: wrapKey, accountId: "acct", recoveryCode: VaultCrypto.randomCode(24))))
        let store = MemoryStore(["harborUserId": "acct"]), secrets = MemoryStore()
        let harbor = HarborAccount(store: store, secrets: secrets, http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test")
        let vault = Vault(store: store, secrets: secrets, harbor: harbor, sync: service)
        await vault.rememberPasswordKey(wrapKey)
        #expect(await vault.status() == .off)
        await vault.ingest(try await service.state())
        #expect(await vault.status() == .ready)
        #expect(secrets.string("vaultKey.acct") == raw.base64EncodedString())
        // The key and the documents live apart: the key in the keychain, the sealed documents in the store.
        #expect(store.string("vaultKey.acct") == nil)
        #expect(store.string("vaultDocs") != nil)
        await vault.forget()
        #expect(secrets.keys.isEmpty)
        #expect(store.string("vaultDocs") == nil)
        #expect(await vault.status() == .off)
    }

    @Test func anotherDeviceHandsTheKeyOver() async throws {
        let raw = VaultCrypto.newVaultKey()
        let service = FakeService()
        service.put("account:vaultkeys", rev: 1, ["kid": .string(VaultCrypto.keyId(of: raw))])
        let store = MemoryStore(["harborUserId": "acct"])
        let harbor = HarborAccount(store: store, secrets: MemoryStore(), http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test")
        let vault = Vault(store: store, secrets: MemoryStore(), harbor: harbor, sync: service)
        await vault.ingest(try await service.state())
        #expect(await vault.status() == .locked)
        let code = try await vault.requestLink(name: String(repeating: "x", count: 80))
        let link = try #require(service.value("account:vaultlink")?.object)
        let requests = try #require(link["requests"]?.object)
        let id = try #require(requests.keys.first)
        let req = try #require(requests[id]?.object)
        #expect(req["name"]?.string?.count == 60)
        #expect(try await !vault.checkLink())

        // The device that has the key answers as vault-crypto.ts does.
        let answer = try answerLink(raw: raw, code: code, id: id, pub: req["pub"]!.string!)
        var next = link
        next["responses"] = [id: .object(answer)]
        service.put("account:vaultlink", rev: service.rev("account:vaultlink")! , .object(next))
        #expect(try await vault.checkLink())
        #expect(await vault.status() == .ready)
        // The request is withdrawn, and with nothing left the document is cleared.
        #expect(service.value("account:vaultlink") == nil)
    }

    /// The account was asked, then something was written here, and only then did the answer come.
    @Test func anAnswerOlderThanAWriteTakesNothingBack() async throws {
        let (_, _, service, vault) = unlockedVault()
        #expect(try await vault.recordWatched(profile, id: "tt1", season: nil, episode: nil))
        let asked = await vault.asks(), old = try await service.state()
        #expect(try await vault.recordWatched(profile, id: "tt2", season: nil, episode: nil))
        #expect(try await vault.recordOwnership(profile, ids: ["tt3"], on: true, t: 5))
        await vault.ingest(old, asked: asked)
        #expect(await vault.watchedMarks(profile).movies == ["tt1", "tt2"])
        #expect(await vault.owners(profile)["tt3"] != nil)
        // The write got there before the answer was made, and another device has written over it since.
        let (_, _, _, theirs) = unlockedVault(service: service)
        let again = await vault.asks()
        #expect(try await vault.recordWatched(profile, id: "tt4", season: nil, episode: nil))
        #expect(try await theirs.recordWatched(profile, id: "tt5", season: nil, episode: nil))
        await vault.ingest(try await service.state(), asked: again)
        #expect(await vault.watchedMarks(profile).movies == ["tt1", "tt2", "tt4", "tt5"])
        // Of two answers the older comes last.
        let first = await vault.asks(), second = await vault.asks()
        await vault.ingest(try await service.state(), asked: second)
        await vault.ingest(old, asked: first)
        #expect(await vault.watchedMarks(profile).movies.count == 4)
        // A later one that doesn't have a document says that it is gone.
        await vault.ingest([])
        #expect(await vault.watchedMarks(profile).movies.isEmpty)
    }

    /// The other side of a link: what `respondToLink` in vault-crypto.ts sends.
    private func answerLink(raw: Data, code: String, id: String, pub: String) throws -> JSON.Object {
        let key = P256Peer()
        let shared = try key.agree(with: pub)
        let transport = VaultCrypto.hkdf(shared, salt: Data((id + code).utf8), info: "harbor-vault-link-key")
        let sealed = VaultCrypto.aesSeal(transport, raw, aad: "harbor-vault-link|\(id)|\(pub)|\(key.pub)")
        let at = nowMs()
        let macKey = VaultCrypto.hkdf(Data(code.utf8), salt: Data(id.utf8), info: "harbor-vault-link-mac")
        let mac = VaultCrypto.hmac(macKey, Data(["res", id, pub, key.pub, sealed.iv, sealed.ct, String(at)].joined(separator: "|").utf8))
        return ["id": .string(id), "pub": .string(key.pub), "iv": .string(sealed.iv), "ct": .string(sealed.ct), "at": JSON(at), "mac": .string(mac.base64EncodedString())]
    }
}

import CryptoKit

private struct P256Peer {
    let key = P256.KeyAgreement.PrivateKey()
    var pub: String { key.publicKey.x963Representation.base64EncodedString() }
    func agree(with peer: String) throws -> Data {
        let shared = try key.sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(x963Representation: Data(base64Encoded: peer)!))
        return shared.withUnsafeBytes { Data($0) }
    }
}

struct VaultKeyReadTests {
    /// The keychain, counting what is read from it.
    private final class Counting: Store {
        let inner: MemoryStore, reads = Locked<[String]>([])
        init(_ inner: MemoryStore) { self.inner = inner }
        func string(_ key: String) -> String? { reads.withLock { $0.append(key) }; return inner.string(key) }
        func set(_ value: String, for key: String) { inner.set(value, for: key) }
        func remove(_ key: String) { inner.remove(key) }
        var keys: [String] { inner.keys }
    }

    @Test func openingADocumentReadsTheKeyOnce() async {
        let store = MemoryStore(["harborUserId": "acct"]), secrets = Counting(MemoryStore(["vaultKey.acct": testVaultKey.base64EncodedString()]))
        let harbor = HarborAccount(store: store, secrets: MemoryStore(), http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test")
        let vault = Vault(store: store, secrets: secrets, harbor: harbor, sync: FakeService())
        await vault.ingest([["key": "me:vault", "rev": 1, "value": VaultCrypto.sealVault(testVaultKey, context: "acct|me", plain: #"{"stremio":{"authKey":"k"}}"#)]])
        secrets.reads.withLock { $0 = [] }
        #expect(await vault.stremioKey("me") == "k")
        #expect(secrets.reads.withLock { $0 } == ["vaultKey.acct"])
    }
}
