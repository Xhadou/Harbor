import Foundation
import Testing
@testable import HarborKit

// A new profile in one change, and the primary role handed on (primary-handover.ts).
struct PrimaryTests {
    let harbor = FakeHarbor()
    let store = MemoryStore()
    let secrets = MemoryStore()

    func setup() async throws -> (Vault, VaultProfileSettings, AccountEdits) {
        let account = harbor.account(store: store, secrets: secrets)
        _ = try await account.signIn(username: "sam", password: "correct horse")
        secrets.set(testVaultKey.base64EncodedString(), for: "vaultKey.acct-1")
        let vault = Vault(store: store, secrets: secrets, harbor: account, sync: harbor.docs)
        let settings = VaultProfileSettings(vault: vault)
        return (vault, settings, AccountEdits(harbor: account, vault: vault, settings: settings, store: store))
    }

    func done(_ e: AccountEdit) -> [Profile]? { if case .done(let list, _) = e { list } else { nil } }

    let roster: JSON.Object = ["profiles": [["syncId": "a", "name": "Ann", "color": "#7dd3fc", "isPrimary": true, "secret": 1]]]

    @Test func aProfileIsMadeWholeInOneChange() throws {
        var d = ProfileDraft(colour: "#a78bfa")
        d.name = "  Bo  "
        d.avatar = "/avatars/harbor_cat_01.webp"
        d.lockedTabs = ["sports"]
        d.shares = false
        d.settingsLinked = false
        let doc = try #require(addProfile(roster, syncId: "b", d, now: 5))
        let b = try #require(parseRoster(.object(doc)).first { $0.syncId == "b" })
        #expect(b.name == "Bo" && b.avatar == d.avatar && b.color == d.colour && !b.isPrimary)
        #expect(b.lockedTabs == ["sports"] && b.shareWith == nil && !b.settingsLinked)
        #expect(doc["profiles"]?.array?.first?["secret"]?.looseInt == 1)

        // A child: its age and limit, and no locks or login of its own.
        d.kid = .init(age: 9, minutes: 60)
        let kid = try #require(addProfile(roster, syncId: "c", d, now: 5).flatMap { parseRoster(.object($0)).last })
        #expect(kid.kid && kid.age == 9 && kid.curfewMinutes == 60 && kid.lockedTabs.isEmpty && kid.shareWith == "a" && kid.settingsLinked)
        d.name = " "
        #expect(!d.ready && addProfile(roster, syncId: "d", d, now: 5) == nil)
    }

    @Test func theRoleGoesToOneOtherGrownUp() throws {
        var doc = try #require(addProfile(roster, syncId: "b", ProfileDraft.of("Bo"), now: 5))
        doc = try #require(addProfile(doc, syncId: "c", ProfileDraft.of("Cy", kid: true), now: 5))
        #expect(setPrimary(doc, syncId: "a", now: 6) == nil)
        #expect(setPrimary(doc, syncId: "c", now: 6) == nil)
        #expect(setPrimary(doc, syncId: "nobody", now: 6) == nil)
        let next = try #require(setPrimary(doc, syncId: "b", now: 6))
        let list = parseRoster(.object(next))
        #expect(list.filter(\.isPrimary).map(\.syncId) == ["b"])
        // Whose Stremio login it is stays as it was.
        #expect(list.first { $0.syncId == "b" }?.shareWith == "a" && loginHolder(list, "a") == "a")
        let stamps = next["profiles"]?.array?.map { $0["updatedAt"]?.looseInt }
        #expect(stamps == [6, 6, 5])
    }

    @Test func keysAreTheHouseholdsUnlessItHadItsOwn() {
        let theirs = ["tmdbKey": "old", "rpdbKey": "same", "rdKey": "debrid"], own = ["tmdbKey": "mine", "rpdbKey": "same", "rdKey": "unused"]
        let h = KeyHandover(["tmdbKey", "rpdbKey", "rdKey", "omdbKey"], borrows: { $0 == "rdKey" }, theirs: { theirs[$0] }, own: { own[$0] })
        // Its own stays; the one it took from the primary becomes its own in place of the one lying unused.
        #expect(h.write == ["rdKey": "debrid"] && h.differ == ["tmdbKey"])
    }

    @Test func signInsMoveWithTheRoleAndAreNeverCopied() async throws {
        let (vault, _, edits) = try await setup()
        var list = try #require(done(await edits.firstProfile()))
        list = try #require(done(await edits.add(named("Nora", list))))
        let (sam, nora) = (list[0], list[1])
        let main = sam.syncId
        let trackers = Trackers(store: store, secrets: secrets, version: "test", primary: { main })
        let trakt = TrackerSession(access: "acc", refresh: "ref", expiresAt: 2_000_000_000_000, username: "sam")
        let simkl = TrackerSession(access: "s1", refresh: "r1", expiresAt: 2_000_000_000_000, username: "sam")
        let hers = TrackerSession(access: "s2", refresh: "r2", expiresAt: 2_000_000_000_000, username: "nora")
        await trackers.save(sam.syncId, .trakt, trakt)
        await trackers.save(sam.syncId, .simkl, simkl)
        await trackers.setSource(nora.syncId, Tracker.simkl.key, "own")
        await trackers.save(nora.syncId, .simkl, hers)
        #expect(try await vault.writeSealedSetting(sam.syncId, "tmdbKey", "household"))
        #expect(await edits.setPrivilege("canAddProfiles", true, active: sam, profiles: list))

        // Only the primary may, and never to itself.
        #expect(await edits.makePrimary(sam, trackers: trackers, active: sam, profiles: list) == .ignored)
        #expect(await edits.makePrimary(nora, trackers: trackers, active: nora, profiles: list) == .ignored)
        let after = try #require(done(await edits.makePrimary(nora, trackers: trackers, active: sam, profiles: list)))
        #expect(after.first(where: \.isPrimary)?.syncId == nora.syncId)
        #expect(await vault.sealedSetting(nora.syncId, "tmdbKey") == "household")
        #expect(await edits.privileges(after)["canAddProfiles"])

        let now = Trackers(store: store, secrets: secrets, version: "test", primary: { nora.syncId })
        // Trakt was the household's: hers now, and Sam goes on with it through her.
        #expect(await now.entries(sam.syncId)[Tracker.trakt.key]?.v == nil)
        #expect(await now.session(nora.syncId, .trakt)?.username == "sam")
        #expect(await now.session(sam.syncId, .trakt)?.username == "sam")
        // Simkl each had of their own, and each keeps it.
        #expect(await now.session(nora.syncId, .simkl)?.username == "nora")
        #expect(await now.session(sam.syncId, .simkl)?.username == "sam")
        #expect(await now.source(sam.syncId, "tmdbKey") == "primary")
    }

    @Test func anImportAddsAndNeverTakesAway() async throws {
        let (vault, _, edits) = try await setup()
        var list = try #require(done(await edits.firstProfile()))
        list = try #require(done(await edits.add(named("Nora", list))))
        let (sam, nora) = (list[0].syncId, list[1].syncId)
        #expect(try await vault.recordWatched(sam, id: "tt1", season: nil, episode: nil))
        #expect(try await vault.recordWatched(sam, id: "tt2", season: 1, episode: 2))
        #expect(try await vault.recordWatched(nora, id: "tt3", season: nil, episode: nil))
        #expect(try await vault.copy(from: sam, to: nora, [.watched]))
        let marks = await vault.watchedMarks(nora), sams = await vault.watchedMarks(sam)
        #expect(marks.movies == ["tt1", "tt3"] && marks.episodes == sams.episodes && !marks.episodes.isEmpty)
        #expect(await vault.watchedMarks(sam).movies == ["tt1"])
        #expect(try await vault.copy(from: sam, to: nora, [.watchlist]))
    }

    /// A profile with a Stremio login has its marks and places there, not in its vault.
    @Test func whatStremioKeepsIsCopiedToo() async throws {
        let (vault, _, edits) = try await setup()
        var list = try #require(done(await edits.firstProfile()))
        list = try #require(done(await edits.add(named("Nora", list))))
        let (sam, nora) = (list[0].syncId, list[1].syncId), day = "2026-12-01T10:00:00.000Z"
        let videos = (1...3).map { Video(id: "tt2:1:\($0)", season: 1, episode: $0, released: "2020-01-0\($0)T00:00:00.000Z") }
        let library = [
            LibItem(id: "tt1", name: "Film", type: "movie", removed: true, state: LibState(flaggedWatched: 1, lastWatched: day)),
            LibItem(id: "tt2", name: "Show", type: "series", state: LibState(timeOffset: 600_000, duration: 3_000_000, videoId: "tt2:1:3", watched: WatchedBits.encode(["1:1", "1:2"], videos), lastWatched: day)),
            LibItem(id: "tt3", name: "Never", type: "movie", mtime: day, state: LibState()),
            LibItem(id: "tt4", name: "No list", type: "series", state: LibState(watched: "tt4:1:1:1:eJxjAAAAAQAB", lastWatched: day)),
        ]
        #expect(ProfileCopy.ticked(library).map(\.id) == ["tt2", "tt4"])
        let all = ProfileCopy.history(library, [.watched, .places], episodes: ["tt2": videos]) { _ in nil }
        #expect(try await vault.copy(from: sam, to: nora, [.watched, .places], elsewhere: all))
        let marks = await vault.watchedMarks(nora)
        #expect(marks.movies == ["tt1"] && marks.episodes == ["tt2|1|1", "tt2|1|2"])
        #expect(await vault.privateContinue(nora) { _ in nil }.map(\.id) == ["tt2"])
        #expect(await vault.keptPlaces(nora).place(["tt2"], SeasonEpisode(season: 1, episode: 3))?.ms == 600_000)
        #expect(await vault.watchedMarks(sam).movies.isEmpty)
        #expect(ProfileCopy.history(library, [.settings], episodes: [:]) { _ in nil }.isEmpty)
    }

    @Test func addonsAreMergedOrReplaced() {
        func addon(_ url: String, _ name: String) -> JSON.Object { ["transportUrl": .string(url), "manifest": ["id": .string(name), "name": .string(name)]] }
        let cinemeta = addon("https://v3-cinemeta.strem.io/manifest.json", "Cinemeta"), a = addon("https://a.example/manifest.json", "A"), b = addon("https://b.example/manifest.json", "B")
        #expect(ProfileCopy.usual([a, cinemeta]) == ["https://v3-cinemeta.strem.io/manifest.json"])
        let picked: Set = ["https://a.example/manifest.json", "https://v3-cinemeta.strem.io/manifest.json"]
        #expect(ProfileCopy.addons([cinemeta, a], picked: picked, into: [b], .merge) == [b, cinemeta, a])
        // Nothing in common: there is nothing to replace.
        #expect(ProfileCopy.addons([cinemeta, a], picked: picked, into: [b], .replace) == [b, cinemeta, a])
        #expect(ProfileCopy.overlap(picked, [b, a]) == 1)
        #expect(ProfileCopy.addons([cinemeta, a], picked: picked, into: [b, a], .replace) == [cinemeta, a])
        #expect(ProfileCopy.addons([cinemeta, a], picked: picked, into: [b, a], .merge) == [b, a, cinemeta])
    }
}

extension ProfileDraft {
    static func of(_ name: String, kid: Bool = false) -> ProfileDraft {
        var d = ProfileDraft(colour: "#60a5fa")
        d.name = name
        d.kid = kid ? .init() : nil
        return d
    }
}
