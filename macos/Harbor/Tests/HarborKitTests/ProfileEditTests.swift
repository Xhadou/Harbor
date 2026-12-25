import Testing
@testable import HarborKit

struct ProfileEditTests {
    private func parse(_ s: String) -> JSON.Object { try! JSON(parsing: s).object! }

    private var roster: JSON.Object {
        parse(
            ##"{"profiles":["## +
                ##"{"syncId":"main","name":"Mum","avatar":null,"color":"#7dd3fc","isPrimary":true,"kid":null,"hideContent":{"adult":true},"lockedTabs":null,"settingsLinked":true,"createdAt":1,"updatedAt":1,"deletedAt":null,"future":"kept"},"## +
                ##"{"syncId":"rosa","name":"Rosa","avatar":"/avatars/harbor_cat_01.webp","color":"#60a5fa","isPrimary":false,"kid":{"age":9,"curfewMinutes":null},"shareStremioWith":"main","settingsLinked":true,"createdAt":2,"updatedAt":2,"deletedAt":null}"## +
                ##"],"v":3}"##
        )
    }

    private func profile(_ v: JSON.Object, _ id: String) -> JSON.Object {
        v["profiles"]!.array!.first { $0.object!["syncId"]!.text == id }!.object!
    }

    private func str(_ o: JSON.Object, _ k: String) -> String? { o[k]?.text }

    @Test func addRenameRemove() {
        let roster = self.roster
        let added = addProfile(roster, syncId: "s_new", name: "Dev", colour: "#a78bfa", avatar: nil, now: 50)!
        let dev = profile(added, "s_new")
        #expect(str(dev, "name") == "Dev")
        #expect(str(dev, "color") == "#a78bfa")
        #expect(str(dev, "isPrimary") == "false")
        // As the Mac makes one: it uses the primary's Stremio login until it signs in to its own.
        #expect(str(dev, "shareStremioWith") == "main")
        #expect(dev["kid"] == .null)
        #expect(dev["deletedAt"] == .null)
        #expect(str(dev, "createdAt") == "50")
        #expect(str(dev, "updatedAt") == "50")
        // Everything else as it was.
        #expect(roster["v"] == added["v"])
        #expect(profile(roster, "main") == profile(added, "main"))
        #expect(profile(roster, "rosa") == profile(added, "rosa"))

        let renamed = renameProfile(added, syncId: "rosa", name: "  Rosa B  ", now: 60)!
        let rosa = profile(renamed, "rosa")
        #expect(str(rosa, "name") == "Rosa B")
        #expect(str(rosa, "updatedAt") == "60")
        #expect(str(rosa, "avatar") == "/avatars/harbor_cat_01.webp")
        #expect(profile(roster, "rosa")["kid"] == rosa["kid"])

        let coloured = setProfileColour(renamed, syncId: "rosa", colour: "#fb923c", now: 61)!
        #expect(str(profile(coloured, "rosa"), "color") == "#fb923c")
        // A colour takes the picture's place.
        #expect(profile(coloured, "rosa")["avatar"] == .null)
        let pictured = setProfilePicture(coloured, syncId: "rosa", avatar: "/avatars/harbor_space_01.webp", now: 62)!
        #expect(str(profile(pictured, "rosa"), "avatar") == "/avatars/harbor_space_01.webp")

        let limited = setDailyLimit(pictured, syncId: "rosa", minutes: 90, now: 63)!
        let kid = profile(limited, "rosa")["kid"]!.object!
        #expect(str(kid, "curfewMinutes") == "90")
        #expect(str(kid, "age") == "9")
        let grown = setKid(limited, syncId: "rosa", on: false, now: 64)!
        #expect(profile(grown, "rosa")["kid"] == .null)
        let kidAgain = setKid(grown, syncId: "rosa", on: true, now: 65)!
        #expect(str(profile(kidAgain, "rosa")["kid"]!.object!, "age") == "7")

        let removed = removeProfile(kidAgain, syncId: "rosa", active: "main", heir: nil, now: 70)!
        // A removal stays on the roster as a tombstone, so a third device doesn't send it back.
        #expect(str(profile(removed, "rosa"), "deletedAt") == "70")
        #expect(str(profile(removed, "rosa"), "updatedAt") == "70")
        #expect(parseRoster(.object(removed)).allSatisfy { $0.syncId != "rosa" })
        #expect(parseRoster(.object(removed)).map(\.syncId) == ["main", "s_new"])
        #expect(str(profile(removed, "main"), "future") == "kept")
        #expect(roster["v"] == removed["v"])
    }

    @Test func firstProfileIsThePrimary() {
        let first = addProfile(JSON.Object(), syncId: "s_1", name: "Sam", colour: "#7dd3fc", avatar: nil, now: 5)!
        let sam = profile(first, "s_1")
        #expect(str(sam, "isPrimary") == "true")
        #expect(sam["shareStremioWith"] == nil)
    }

    @Test func neverRemovesPrimaryOrActive() {
        let roster = self.roster
        #expect(removeProfile(roster, syncId: "main", active: "rosa", heir: nil, now: 9) == nil)
        #expect(removeProfile(roster, syncId: "rosa", active: "rosa", heir: nil, now: 9) == nil)
        #expect(removeProfile(roster, syncId: "gone", active: "main", heir: nil, now: 9) == nil)
        // A primary is never a kid profile, as on the Mac.
        #expect(setKid(roster, syncId: "main", on: true, now: 9) == nil)
        #expect(removeProfile(roster, syncId: "rosa", active: "main", heir: nil, now: 9) != nil)
    }

    @Test func aBlankNameChangesNothing() {
        #expect(renameProfile(roster, syncId: "rosa", name: "   ", now: 9) == nil)
        #expect(addProfile(roster, syncId: "s_x", name: " ", colour: "#7dd3fc", avatar: nil, now: 9) == nil)
    }

    // Rosa is the primary now, still on the Stremio login Mum holds.
    private var handedOn: JSON.Object {
        parse(
            ##"{"profiles":["## +
                ##"{"syncId":"main","name":"Mum","color":"#7dd3fc","isPrimary":false,"kid":null,"createdAt":1,"updatedAt":1,"deletedAt":null},"## +
                ##"{"syncId":"rosa","name":"Rosa","color":"#60a5fa","isPrimary":true,"kid":null,"shareStremioWith":"main","createdAt":2,"updatedAt":2,"deletedAt":null},"## +
                ##"{"syncId":"nora","name":"Nora","color":"#60a5fa","isPrimary":false,"kid":{"age":7},"shareStremioWith":"main","createdAt":3,"updatedAt":3,"deletedAt":null}"## +
                ##"]}"##
        )
    }

    @Test func theLoginStaysWithItsHolderWhenThePrimaryChanges() {
        let handedOn = self.handedOn
        let list = parseRoster(.object(handedOn))
        #expect(loginHolder(list, "rosa") == "main")
        #expect(loginHolder(list, "main") == "main")
        // A new profile goes straight to the holder, not through the primary.
        let added = addProfile(handedOn, syncId: "s_new", name: "Dev", colour: "#a78bfa", avatar: nil, now: 9)!
        #expect(str(profile(added, "s_new"), "shareStremioWith") == "main")
        let circle = list.map { p -> Profile in
            var p = p
            if p.syncId == "main" { p.shareWith = "rosa" }
            return p
        }
        #expect(loginHolder(circle, "nora") == "rosa")
    }

    @Test func removingTheHolderPassesTheLoginOn() {
        let handedOn = self.handedOn
        #expect(loginHeir(parseRoster(.object(handedOn)), "main") == "rosa")
        #expect(loginHeir(parseRoster(.object(handedOn)), "nora") == nil)
        let next = removeProfile(handedOn, syncId: "main", active: "rosa", heir: "rosa", now: 80)!
        #expect(parseRoster(.object(next)).map(\.syncId) == ["rosa", "nora"])
        #expect(profile(next, "rosa")["shareStremioWith"] == .null)
        #expect(str(profile(next, "nora"), "shareStremioWith") == "rosa")
        #expect(str(profile(next, "nora"), "updatedAt") == "80")
        // The roster changed under the device: whoever was given the login isn't who takes it over.
        #expect(removeProfile(handedOn, syncId: "main", active: "rosa", heir: "nora", now: 80) == nil)
        #expect(removeProfile(handedOn, syncId: "main", active: "rosa", heir: nil, now: 80) == nil)
    }

    @Test func aRemovedProfilesPreferencesAreFoundWhereverItsIdIs() throws {
        let gone = removedProfiles(try JSON(parsing: ##"{"profiles":[{"syncId":"s_a","deletedAt":5},{"syncId":"s_b","deletedAt":null},{"syncId":"s_c"}]}"##))
        #expect(gone == ["s_a"])
        for k in ["sharedPin.s_a", "pinTries.own.s_a", "speed.s_a.tt1", "recentSearches/s_a", "tracker.trakt.s_a"] { #expect(keptFor(k, gone), "\(k)") }
        for k in ["sharedPin.s_ab", "lastProfile", "speed.s_b.tt1"] { #expect(!keptFor(k, gone), "\(k)") }
    }

    // MARK: the roster as it is shared

    private var shared: JSON.Object {
        parse(
            ##"{"profiles":[{"syncId":"main","name":"Mum","isPrimary":true,"updatedAt":1},"## +
                ##"{"syncId":"kid","name":"Nora","shareStremioWith":"main","kid":null,"updatedAt":2}],"v":3}"##
        )
    }

    @Test func ownLoginChangesOnlyThatProfile() {
        let shared = self.shared
        let next = withShare(shared, syncId: "kid", shareWith: nil, now: 99)!
        let kid = profile(next, "kid")
        #expect(kid["shareStremioWith"] == .null)
        #expect(str(kid, "updatedAt") == "99")
        #expect(str(kid, "name") == "Nora")
        #expect(profile(shared, "main") == profile(next, "main"))
        #expect(shared["v"] == next["v"])
    }

    @Test func sharingNamesThePrimary() {
        let next = withShare(withShare(shared, syncId: "kid", shareWith: nil, now: 5)!, syncId: "kid", shareWith: "main", now: 6)!
        #expect(str(profile(next, "kid"), "shareStremioWith") == "main")
    }

    @Test func aMissingProfileChangesNothing() {
        #expect(withShare(shared, syncId: "gone", shareWith: nil, now: 1) == nil)
    }
}
